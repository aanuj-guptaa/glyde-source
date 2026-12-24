// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EdgePad",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Automatic updates, the standard updater for Mac apps outside the App Store.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "CMultitouch"),
        .executableTarget(name: "EdgePad", dependencies: [
            "CMultitouch",
            .product(name: "Sparkle", package: "Sparkle"),
        ])
    ]
)
