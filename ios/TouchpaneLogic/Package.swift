// swift-tools-version: 6.0
// Pure logic for Touchpane (Mac, Watch and iPhone apps), tested on the Mac with `swift test` (no simulator).
import PackageDescription

let package = Package(
    name: "TouchpaneLogic",
    platforms: [.iOS("26.0"), .macOS("15.0"), .watchOS("26.0")],
    products: [.library(name: "TouchpaneLogic", targets: ["TouchpaneLogic"])],
    targets: [
        .target(name: "TouchpaneLogic"),
        .testTarget(name: "TouchpaneLogicTests", dependencies: ["TouchpaneLogic"]),
    ]
)
