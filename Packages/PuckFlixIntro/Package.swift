// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PuckFlixIntro",
    platforms: [.iOS(.v15), .tvOS(.v15), .macOS(.v12)],
    products: [.library(name: "PuckFlixIntro", targets: ["PuckFlixIntro"])],
    targets: [
        .target(name: "PuckFlixArtwork", linkerSettings: [.linkedFramework("CoreGraphics")]),
        .target(name: "PuckFlixIntro", dependencies: ["PuckFlixArtwork"]),
        .testTarget(name: "ArtworkTests", dependencies: ["PuckFlixArtwork"])
    ]
)
