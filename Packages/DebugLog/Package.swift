// swift-tools-version: 5.9
// Pure, Linux-testable pieces of the on-device debug log (line format, channels, firmware console
// reassembly, retention and export selection). No Foundation-only-on-Apple APIs, no I/O policy here.
import PackageDescription

let package = Package(
    name: "DebugLog",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "DebugLog", targets: ["DebugLog"])],
    targets: [
        .target(name: "DebugLog"),
        .testTarget(name: "DebugLogTests", dependencies: ["DebugLog"]),
    ]
)
