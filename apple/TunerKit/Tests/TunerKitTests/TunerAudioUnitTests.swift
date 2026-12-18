import AudioToolbox
import AVFoundation
import XCTest
@testable import TunerKit

/// The audio unit in-process (no host, nothing registered): audio through it,
/// the pedal's TUNER message into it, its MIDI out (PITCH).
final class TunerAudioUnitTests: XCTestCase {
  private func fourCC(_ s: String) -> OSType { s.utf8.reduce(0) { $0 << 8 | OSType($1) } }

  // tuner_frame(true) and (false) as the firmware makes them (sysex/codec.nim)
  private let OPEN: [UInt8] = [240, 125, 73, 67, 72, 0, 1, 124, 107, 60, 54, 15, 247]
  private let CLOSED: [UInt8] = [240, 125, 73, 67, 72, 0, 0, 106, 10, 32, 14, 8, 247]

  func testBypassedUntilThePedalSaysItsTunerIsOpen() throws {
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
    func taken() -> [[UInt8]] { lock.lock(); defer { lock.unlock() }; let o = out; out = []; return o }

    run(seconds: 0.5)
    XCTAssertEqual(taken(), [], "closed: nothing sent")
    OPEN.withUnsafeBufferPointer { _ = schedule(AUEventSampleTimeImmediate, 0, $0.count, $0.baseAddress!) }
    run(seconds: 1)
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
    CLOSED.withUnsafeBufferPointer { _ = schedule(AUEventSampleTimeImmediate, 0, $0.count, $0.baseAddress!) }
    run(seconds: 0.1)
    XCTAssertEqual(taken().map { PedalSysEx.pitchReading($0) }, [PitchReading.none], "closed: no pitch")
    run(seconds: 0.5)
    XCTAssertEqual(taken(), [], "closed again: nothing")
    XCTAssertEqual(changed, 0, "the audio through untouched")
  }
}
