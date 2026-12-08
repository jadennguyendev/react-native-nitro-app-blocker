// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "AppBlockerLogic",
  platforms: [.macOS(.v13)],
  targets: [
    .target(name: "AppBlockerLogic", path: "Shared", sources: ["AppBlockerLogic.swift"]),
    .testTarget(name: "AppBlockerLogicTests", dependencies: ["AppBlockerLogic"], path: "Tests/AppBlockerLogicTests"),
  ]
)
