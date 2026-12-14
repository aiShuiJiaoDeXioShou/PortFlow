// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "PortFlow",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "PortFlowApp", targets: ["PortFlowApp"]),
    .library(name: "PortFlowCore", targets: ["PortFlowCore"]),
    .executable(name: "portflow", targets: ["PortFlowCLI"]),
  ],
  targets: [
    .target(name: "PortFlowCore"),
    .executableTarget(name: "PortFlowApp", dependencies: ["PortFlowCore"]),
    .executableTarget(name: "PortFlowCLI", dependencies: ["PortFlowCore"]),
    .testTarget(name: "PortFlowCoreTests", dependencies: ["PortFlowCore"]),
  ]
)
