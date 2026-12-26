// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FaceKit",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "FaceKit", targets: ["FaceKit"])],
    targets: [
        .target(name: "FaceKit"),
        .testTarget(name: "FaceKitTests", dependencies: ["FaceKit"]),
    ]
)
