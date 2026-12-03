#if canImport(AppKit)
import XCTest

@testable import LauncherApp

/// The native views against the reference's states (fixtures/), one test
/// per state as each is built.
@MainActor
final class ParityStateTests: XCTestCase {
    /// Nothing drawn: only the panel's tint over the backdrop.
    func testBackground() throws {
        try Snapshot.check("00-background", PanelTint())
    }
}
#endif
