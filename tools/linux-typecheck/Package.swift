// swift-tools-version:5.9
// Linux-only type check of the app's non-UI sources (BLE/Collect/Data/App model) against stub
// CoreBluetooth and a type-only Combine stub. Not a build of the app; CI on macOS is.
// usage: tools/linux-typecheck/check.sh
import PackageDescription

let package = Package(
    name: "AppCoreCheck",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../Packages/WhoopProtocol"),
        .package(path: "../../Packages/WhoopStore"),
    ],
    targets: [
        .target(name: "CoreBluetooth"),
        .target(name: "CombineStub"),
        .target(name: "AppCore", dependencies: [
            "CoreBluetooth", "CombineStub",
            .product(name: "WhoopProtocol", package: "WhoopProtocol"),
            .product(name: "WhoopStore", package: "WhoopStore"),
        ]),
        .testTarget(name: "AppCoreTests", dependencies: [
            "AppCore", "CoreBluetooth", "CombineStub",
            .product(name: "WhoopProtocol", package: "WhoopProtocol"),
            .product(name: "WhoopStore", package: "WhoopStore"),
        ], resources: [.copy("Resources")]),
    ]
)
