// swift-tools-version:5.7
// The engine for the "iCap'n" plugin (apple/PLUGIN.md): the firmware's own code, native
// (IcapEngine.xcframework, made by ../build_engine.sh: not in git), and IcapEngine, which runs
// it on its own clock and queue, takes MIDI in from the host and the editor, and hands what it
// sends back out (MIDI to the host, SysEx to the editor). `swift test` runs it on a Mac.
import PackageDescription

let package = Package(
  name: "EngineKit",
  platforms: [.iOS(.v16), .macOS(.v12)],
  products: [.library(name: "EngineKit", targets: ["EngineKit"])],
  targets: [
    .binaryTarget(name: "CIcapEngine", path: "IcapEngine.xcframework"),
    .target(name: "EngineKit", dependencies: ["CIcapEngine"]),
    .testTarget(name: "EngineKitTests", dependencies: ["EngineKit"]),
  ]
)
