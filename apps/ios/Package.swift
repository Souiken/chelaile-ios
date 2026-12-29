// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "TransitCore", platforms: [.macOS(.v13), .iOS(.v17)],
    targets: [.target(name: "TransitCore"),
              .testTarget(name: "TransitCoreTests", dependencies: ["TransitCore"])])
