// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LaunchStation",
    platforms: [.macOS("26.0")],
    targets: [
        // Pure logic: layout, search, gesture recognition. No AppKit, fully unit tested.
        .target(name: "LaunchStationCore"),
        // Objective-C shim over IconServices and MultitouchSupport, resolved at run time.
        .target(name: "IconBridge", linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("IOKit")]),
        .executableTarget(name: "LaunchStation", dependencies: ["LaunchStationCore", "IconBridge"]),
        .testTarget(name: "LaunchStationCoreTests", dependencies: ["LaunchStationCore"]),
        .testTarget(name: "LaunchStationTests", dependencies: ["LaunchStation", "LaunchStationCore"]),
    ],
    swiftLanguageModes: [.v5]
)
