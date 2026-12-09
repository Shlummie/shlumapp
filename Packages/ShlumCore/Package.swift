// swift-tools-version: 6.0
// Platform-neutral logic for shlumapp. Foundation only, so it builds and tests on
// macOS, iOS and the Windows Swift toolchain (see scripts/swift-test-windows.sh).
import PackageDescription

let libraries = ["ChecklistCore", "MathCore"]
/// SHLUMCORE_ONLY=<library> builds and tests just that library and its tests, so work on one
/// library is never blocked by an unfinished edit in the other.
let selected = Context.environment["SHLUMCORE_ONLY"].map { [$0] } ?? libraries

let package = Package(
    name: "ShlumCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: selected.map { .library(name: $0, targets: [$0]) },
    targets: selected.flatMap { name -> [Target] in
        [
            .target(name: name),
            .testTarget(name: "\(name)Tests", dependencies: [.target(name: name)]),
        ]
    }
)
