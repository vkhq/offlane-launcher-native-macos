#if canImport(AppKit)
import SwiftUI

/// Where views report the frames of their named parts, for the parity checks
/// to compare with the reference's probes (reference/harness/probes.mjs).
/// Frames are in points, from the panel's top left.
enum Probe {
    static let space = "panel"

    struct Frames: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }
}

extension View {
    /// Reports this view's frame under `name` (`row-0`, `search-row`…).
    func probe(_ name: String) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: Probe.Frames.self,
                    value: [name: proxy.frame(in: .named(Probe.space))]
                )
            }
        )
    }

    /// The panel's own frame is the space probes are measured in.
    func probeSpace() -> some View {
        coordinateSpace(name: Probe.space)
    }
}
#endif
