// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PlanteBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PlanteBar", path: "Sources/PlanteBar"),
        .testTarget(name: "PlanteBarTests", dependencies: ["PlanteBar"], path: "Tests/PlanteBarTests"),
    ]
)
