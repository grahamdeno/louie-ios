// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LouieEngine",
    products: [
        .library(name: "LouieEngine", targets: ["LouieEngine"])
    ],
    targets: [
        .target(name: "LouieEngine"),
        .testTarget(name: "LouieEngineTests", dependencies: ["LouieEngine"])
    ]
)
