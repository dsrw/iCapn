// swift-tools-version:5.7
// The tuner (TUNER.md): pitch detection (YIN, plain Swift), the pitch as note +
// 14-bit pitch bend, the pedal's TUNER message, and the audio unit itself
// (TunerAudioUnit), which the AUv3 extension (../iCapnTuner) makes. `swift test`
// runs it all on a Mac, the audio unit rendered in-process.
import PackageDescription

let package = Package(
  name: "TunerKit",
  platforms: [.iOS(.v16), .macOS(.v12)],
  products: [.library(name: "TunerKit", targets: ["TunerKit"])],
  targets: [
    .target(name: "TunerKit"),
    .testTarget(name: "TunerKitTests", dependencies: ["TunerKit"]),
  ]
)
