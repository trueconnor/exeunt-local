// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ExeuntRegressionTests",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "Exeunt", path: "Exeunt", sources: ["QuitPolicy.swift", "CloseEvidence.swift"]),
        .testTarget(name: "ExeuntTests", dependencies: ["Exeunt"], path: "ExeuntTests")
    ]
)
