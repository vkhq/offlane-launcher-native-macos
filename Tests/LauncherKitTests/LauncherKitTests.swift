import Testing

@testable import LauncherKit

@Test func versionIsSemantic() {
    let parts = LauncherKit.version.split(separator: ".")
    #expect(parts.count == 3)
    #expect(parts.allSatisfy { Int($0) != nil })
}
