// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MyDock",
    platforms: [.macOS("27.0")],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "MyDockKit"),
        .executableTarget(
            name: "MyDock",
            dependencies: ["MyDockKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "MyDockKitTests", dependencies: ["MyDockKit"]),
    ]
)
