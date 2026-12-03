import Foundation

/// One way a native probe differs from the reference.
public struct GeometryMismatch: Sendable, Equatable, CustomStringConvertible {
    public enum Kind: Sendable, Equatable {
        /// Both have it, more than the tolerance apart.
        case moved(reference: ParityRect, actual: ParityRect)
        /// The reference has it; the native view didn't report it.
        case missing
        /// The native view reported a probe the reference doesn't have.
        case unknown
    }

    public let probe: String
    public let kind: Kind

    public var description: String {
        switch kind {
        case let .moved(r, a):
            "\(probe): \(GeometryCheck.text(a)), reference \(GeometryCheck.text(r))"
        case .missing: "\(probe): not reported by the native view"
        case .unknown: "\(probe): not in the reference"
        }
    }
}

/// The geometry half of the parity rule (plan 4.4): every probed element
/// within ±0.5 pt of the reference.
public enum GeometryCheck {
    public static let tolerance = 0.5

    /// Compares the native probes with the reference's named ones. Only the
    /// names `required` matches are required (a view built step by step
    /// reports more as it grows); every reported probe must match.
    public static func compare(
        reference: [String: ReferenceElement],
        actual: [String: ParityRect],
        required: (String) -> Bool = { _ in true },
        tolerance: Double = tolerance
    ) -> [GeometryMismatch] {
        var out: [GeometryMismatch] = []
        for name in Set(reference.keys).union(actual.keys).sorted() {
            switch (reference[name]?.rect, actual[name]) {
            case let (r?, a?):
                let apart = [a.x - r.x, a.y - r.y, a.w - r.w, a.h - r.h].map(abs).max() ?? 0
                if apart > tolerance { out.append(.init(probe: name, kind: .moved(reference: r, actual: a))) }
            case (_?, nil):
                if required(name) { out.append(.init(probe: name, kind: .missing)) }
            case (nil, _?):
                out.append(.init(probe: name, kind: .unknown))
            case (nil, nil):
                break
            }
        }
        return out
    }

    static func text(_ r: ParityRect) -> String {
        func n(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v) }
        return "(\(n(r.x)), \(n(r.y)), \(n(r.w))×\(n(r.h)))"
    }
}
