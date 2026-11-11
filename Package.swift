// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "stalker",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "StalkerCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(name: "StalkerMac", dependencies: ["StalkerCore"]),
        .executableTarget(name: "stalker", dependencies: ["StalkerCore", "StalkerMac"]),
        // The menu bar face. A separate product because it is the one resident
        // process here: `stalker sample` is a 30-second launchd job that exits, and
        // an NSStatusItem has to outlive that. Nothing installs it, and the
        // Homebrew formula installs only `stalker`, so it ships to no one.
        .executableTarget(name: "stalker-bar", dependencies: ["StalkerCore"]),
        .executableTarget(name: "stalker-tests", dependencies: ["StalkerCore", "StalkerMac"]),
    ]
)
