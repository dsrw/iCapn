// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "FMKit",
  platforms: [.macOS("27.0"), .iOS("27.0")],
  products: [.library(name: "FMKit", targets: ["FMKit"])],
  targets: [
    .target(name: "FMKit"),
    .executableTarget(name: "fmrun", dependencies: ["FMKit"]),
  ]
)
