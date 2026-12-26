// swift-tools-version:5.7
// The plugin, "iCap'n" (TUNER.md): the tuner (pitch detection, YIN in plain Swift; the
// pitch as the pedal's PITCH frame; the pedal's TUNER message), the SysEx bridge between
// the pedal and other gear (SysExBridge, over CoreMIDI or a fake), and the audio unit itself
// (TunerAudioUnit), which the AUv3 extension (../iCapnTuner) makes. `swift test` runs it
// all on a Mac, the audio unit rendered in-process and the bridge on a fake MIDI layer.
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
