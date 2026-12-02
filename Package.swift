// swift-tools-version:5.9
// The iOS SDK for Swift Package Manager, from the repository address itself (Xcode: File > Add Package Dependencies).
// The same package, for working inside ios/, is ios/Package.swift.
import PackageDescription

let package = Package(
    name: "AdsorixSDK",
    platforms: [.iOS(.v13)],
    products: [
        .library(name: "AdsorixSDK", targets: ["AdsorixSDK"]),
    ],
    targets: [
        .target(name: "AdsorixSDK", path: "ios/Sources/AdsorixSDK"),
        .testTarget(name: "AdsorixSDKTests", dependencies: ["AdsorixSDK"], path: "ios/Tests/AdsorixSDKTests"),
    ]
)
