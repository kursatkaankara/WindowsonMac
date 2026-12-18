// swift-tools-version:5.9
import PackageDescription

// WOMCore ve `wom` komut satırı aracı yalnızca Foundation kullanır; bu yüzden
// Linux'ta da derlenip test edilebilirler. SwiftUI uygulaması yalnızca macOS'ta
// derlenir.
var products: [Product] = [
    .executable(name: "wom", targets: ["wom"]),
    .library(name: "WOMCore", targets: ["WOMCore"]),
]

var targets: [Target] = [
    .target(
        name: "WOMCore",
        path: "Sources/WOMCore"
    ),
    .executableTarget(
        name: "wom",
        dependencies: ["WOMCore"],
        path: "Sources/wom"
    ),
    .testTarget(
        name: "WOMCoreTests",
        dependencies: ["WOMCore"],
        path: "Tests/WOMCoreTests"
    ),
]

#if os(macOS)
products.append(.executable(name: "WindowsOnMac", targets: ["WindowsOnMac"]))
targets.append(
    .executableTarget(
        name: "WindowsOnMac",
        dependencies: ["WOMCore"],
        path: "Sources/WindowsOnMac"
    )
)
#endif

let package = Package(
    name: "WindowsOnMac",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets,
    swiftLanguageVersions: [.v5]
)
