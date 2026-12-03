// swift-tools-version: 6.0
// Offlane Launcher: the launcher's face on macOS.
// LauncherKit holds what can be built and tested anywhere (Foundation only);
// LauncherApp is the macOS app and compiles to a stub elsewhere.
// No SwiftPM resources: scripts/make-app.sh copies Sources/LauncherApp/Resources
// into the app's Contents/Resources, and tests read their fixtures by path.
import PackageDescription

let package = Package(
    name: "OfflaneLauncher",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "OfflaneLauncher", targets: ["LauncherApp"]),
        .library(name: "LauncherKit", targets: ["LauncherKit"]),
    ],
    targets: [
        .target(name: "LauncherKit"),
        .executableTarget(
            name: "LauncherApp",
            dependencies: ["LauncherKit"],
            exclude: ["Resources"]
        ),
        .testTarget(
            name: "LauncherKitTests",
            dependencies: ["LauncherKit"],
            exclude: ["Fixtures"]
        ),
        .testTarget(
            name: "LauncherAppTests",
            dependencies: ["LauncherApp", "LauncherKit"],
            exclude: ["Goldens"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
