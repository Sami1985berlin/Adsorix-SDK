// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AdsorixSDK",
    platforms: [.iOS(.v13)],
    products: [
        .library(name: "AdsorixSDK", targets: ["AdsorixSDK"]),
    ],
    targets: [
        .target(name: "AdsorixSDK"),
        .testTarget(name: "AdsorixSDKTests", dependencies: ["AdsorixSDK"]),
    ]
)
