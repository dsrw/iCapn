import AudioToolbox
import AVFoundation
import XCTest
@testable import TunerKit

/// The audio unit in-process (no host, nothing registered): audio through it,
/// the pedal's TUNER message into it, its MIDI out (PITCH); its bridge on a fake
/// MIDI layer (no CoreMIDI: nothing reaches real gear).
final class TunerAudioUnitTests: XCTestCase {
  private func fourCC(_ s: String) -> OSType { s.utf8.reduce(0) { $0 << 8 | OSType($1) } }

  // tuner_frame(true) and (false) as the firmware makes them (sysex/codec.nim)
  private let OPEN: [UInt8] = [240, 125, 73, 67, 72, 0, 1, 124, 107, 60, 54, 15, 247]
  private let CLOSED: [UInt8] = [240, 125, 73, 67, 72, 0, 0, 106, 10, 32, 14, 8, 247]

  private var midi: FakeMIDI!

  override func tearDown() { TunerAudioUnit.hubForNewUnits = nil }

  override func setUp() {
    midi = FakeMIDI()
    midi.sources = [PEDAL, MINILAB]
    midi.destinations = [PEDAL, MINILAB]
    TunerAudioUnit.hubForNewUnits = BridgeHub(layer: midi, defaults: UserDefaults(suiteName: "icapn-au-test-\(UUID())")!)
  }

  func testBypassedUntilThePedalSaysItsTunerIsOpen() throws {
    try tune(throughTheHost: true)
  }

  /// A host that drops SysEx (Cubasis): nothing on the plugin's MIDI input; TUNER
  /// comes over the bridge, and PITCH goes to the pedal over it.
  func testTheBridgeWhenTheHostDropsSysEx() throws {
    try tune(throughTheHost: false)
  }

  /// The bridge off: nothing from it, nothing to it.
  func testTheBridgeOff() throws {
    TunerAudioUnit.hubForNewUnits!.enabled = false
    try tune(throughTheHost: true, bridgeOff: true)
  }

  /// A mono track with a stereo insert after it (Cubasis: a guitar in, an amp
  /// out in stereo): one channel in, two out, each a copy of it; tuned the same.
  func testMonoInStereoOut() throws {
    let desc = AudioComponentDescription(componentType: fourCC("aumf"), componentSubType: fourCC("tunr"),
                                         componentManufacturer: fourCC("ICap"), componentFlags: 0, componentFlagsMask: 0)
    let au = try TunerAudioUnit(componentDescription: desc, options: [])
    try au.inputBusses[0].setFormat(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!)
    let lock = NSLock()
    var out: [[UInt8]] = []
    au.midiOutputEventBlock = { _, _, n, bytes in
      lock.lock(); out.append(Array(UnsafeBufferPointer(start: bytes, count: n))); lock.unlock()
      return noErr
    }
    try au.allocateRenderResources()
    defer { au.deallocateRenderResources() }
    let render = au.renderBlock
    guard let schedule = au.scheduleMIDIEventBlock else { return XCTFail("no MIDI in") }
    let frames: AUAudioFrameCount = 256
    let f = 440 * pow(2, (Double(39 - 69) - 0.04) / 12)
    var phase = 0.0
    let input = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!, frameCapacity: frames)!
    let output = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!, frameCapacity: frames)!
    input.frameLength = frames
    output.frameLength = frames
    var time = AudioTimeStamp()
    time.mFlags = .sampleTimeValid
    var wrong = 0
    func run(seconds: Double) {
      for _ in 0..<Int(seconds * 48_000 / Double(frames)) {
        for i in 0..<Int(frames) {
          input.floatChannelData![0][i] = Float(0.4 * sin(phase))
          phase += 2 * .pi * f / 48_000
        }
        var flags = AudioUnitRenderActionFlags()
        let err = render(&flags, &time, frames, 0, output.mutableAudioBufferList) { _, _, n, _, abl in
          let dst = UnsafeMutableAudioBufferListPointer(abl)
          XCTAssertEqual(dst.count, 1, "the input pulled as one channel")
          memcpy(dst[0].mData, input.floatChannelData![0], Int(n) * 4)
          return noErr
        }
        XCTAssertEqual(err, noErr)
        for c in 0..<2 {
          let o = UnsafeMutableAudioBufferListPointer(output.mutableAudioBufferList)[c].mData!.assumingMemoryBound(to: Float.self)
          for i in 0..<Int(frames) where o[i] != input.floatChannelData![0][i] { wrong += 1 }
        }
        time.mSampleTime += Double(frames)
        usleep(1500)
      }
    }
    OPEN.withUnsafeBufferPointer { _ = schedule(AUEventSampleTimeImmediate, 0, $0.count, $0.baseAddress!) }
    run(seconds: 1)
    XCTAssertEqual(wrong, 0, "both outputs the input")
    lock.lock(); let sent = out; lock.unlock()
    var notes = 0
    for case let .note(n, _)? in sent.map({ PedalSysEx.pitchReading($0) }) { notes += 1; XCTAssertEqual(n, 39) }
    XCTAssertGreaterThan(notes, 15, "tuned from the one channel")
  }

  private func tune(throughTheHost host: Bool, bridgeOff: Bool = false) throws {
    let desc = AudioComponentDescription(componentType: fourCC("aumf"), componentSubType: fourCC("tunr"),
                                         componentManufacturer: fourCC("ICap"), componentFlags: 0, componentFlagsMask: 0)
    let au = try TunerAudioUnit(componentDescription: desc, options: [])
    let lock = NSLock()
    var out: [[UInt8]] = []
    au.midiOutputEventBlock = { _, _, n, bytes in
      lock.lock(); out.append(Array(UnsafeBufferPointer(start: bytes, count: n))); lock.unlock()
      return noErr
    }
    try au.allocateRenderResources()
    defer { au.deallocateRenderResources() }
    let render = au.renderBlock
    guard let schedule = au.scheduleMIDIEventBlock else { return XCTFail("no MIDI in") }

    let frames: AUAudioFrameCount = 256
    let f = 440 * pow(2, (Double(39 - 69) - 0.04) / 12)       // E♭2, 4 cents flat
    var phase = 0.0
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    let input = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames)!
    let output = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames)!
    input.frameLength = frames
    output.frameLength = frames
    var time = AudioTimeStamp()
    time.mFlags = .sampleTimeValid
    var changed = 0

    func run(seconds: Double) {
      for _ in 0..<Int(seconds * 48_000 / Double(frames)) {
        for i in 0..<Int(frames) {
          let v = Float(0.4 * sin(phase))
          phase += 2 * .pi * f / 48_000
          input.floatChannelData![0][i] = v
          input.floatChannelData![1][i] = -v
        }
        var flags = AudioUnitRenderActionFlags()
        let err = render(&flags, &time, frames, 0, output.mutableAudioBufferList) { _, _, n, _, abl in
          let dst = UnsafeMutableAudioBufferListPointer(abl)
          let src = UnsafeMutableAudioBufferListPointer(input.mutableAudioBufferList)
          for c in 0..<dst.count {
            if dst[c].mData == nil { dst[c].mData = src[c].mData }
            else { memcpy(dst[c].mData, src[c].mData, Int(n) * 4) }
          }
          return noErr
        }
        XCTAssertEqual(err, noErr)
        for c in 0..<2 {
          let o = UnsafeMutableAudioBufferListPointer(output.mutableAudioBufferList)[c].mData!.assumingMemoryBound(to: Float.self)
          for i in 0..<Int(frames) where o[i] != input.floatChannelData![c][i] { changed += 1 }
        }
        time.mSampleTime += Double(frames)
        usleep(1500)                                             // (the detecting thread's turn)
      }
    }
    func taken() -> [[UInt8]] {
      if host { lock.lock(); defer { lock.unlock() }; let o = out; out = []; return o }
      usleep(20_000)                                             // (the sender thread's turn)
      let d = midi.taken()
      XCTAssertTrue(d.allSatisfy { $0.0 == PEDAL.name }, "PITCH only to the pedal")
      return d.map(\.1)
    }
    func tell(_ m: [UInt8]) {
      if host { m.withUnsafeBufferPointer { _ = schedule(AUEventSampleTimeImmediate, 0, $0.count, $0.baseAddress!) } }
      else { midi.from(PEDAL, m) }
    }
    if !host { lock.lock(); out = []; lock.unlock() }

    run(seconds: 0.5)
    XCTAssertEqual(taken(), [], "closed: nothing sent")
    tell(OPEN)
    run(seconds: 1)
    if bridgeOff {
      XCTAssertTrue(midi.taken().isEmpty, "the bridge off: nothing sent over it")
    }
    let sent = taken()
    let readings = sent.map { PedalSysEx.pitchReading($0) }
    XCTAssertFalse(readings.contains(nil), "open: nothing but PITCH \(sent.prefix(4))")
    var notes = 0
    for case let .note(n, h)? in readings {
      notes += 1
      XCTAssertEqual(n, 39, "E♭2")
      XCTAssertEqual(h, -400, accuracy: 60, "4 cents flat: \(h)")
    }
    XCTAssertGreaterThan(notes, 15, "about 25 readings a second")
    tell(CLOSED)
    run(seconds: 0.1)
    XCTAssertEqual(taken().map { PedalSysEx.pitchReading($0) }, [PitchReading.none], "closed: no pitch")
    run(seconds: 0.5)
    XCTAssertEqual(taken(), [], "closed again: nothing")
    XCTAssertEqual(changed, 0, "the audio through untouched")
    if !host {
      lock.lock(); defer { lock.unlock() }
      XCTAssertGreaterThan(out.count, 15, "the host path too")
    }
    XCTAssertTrue(midi.taken().allSatisfy { $0.0 == PEDAL.name }, "nothing to other gear")
  }
}
