// The plugin's audio unit, as a host drives it: MIDI scheduled in reaches the engine, what the
// engine sends comes out the MIDI output in the render cycles after, and the host's saved
// state brings the rig back.
import AudioToolbox
import AVFoundation
import XCTest
@testable import EngineKit

final class AudioUnitTests: XCTestCase {
  func testAHostsMIDIInAndOutAndItsState() throws {
    let desc = AudioComponentDescription(componentType: fourCC("aumi"), componentSubType: fourCC("icap"),
                                         componentManufacturer: fourCC("ICap"), componentFlags: 0, componentFlagsMask: 0)
    let au = try IcapAudioUnit(componentDescription: desc, options: [])
    defer { IcapEngine.shared.stop() }
    XCTAssertEqual(au.midiOutputNames, ["iCap'n", "Controllers"])   // (its controllers' traffic apart)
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
    var editor: [[UInt8]] = []
    let token = IcapEngine.shared.listen { m in lock.lock(); editor.append(m); lock.unlock() }
    defer { IcapEngine.shared.unlisten(token) }

    let frames: AUAudioFrameCount = 256
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames)!
    buffer.frameLength = frames
    var time = AudioTimeStamp()
    time.mFlags = .sampleTimeValid
    func run(seconds: Double) {
      for _ in 0..<Int(seconds * 48_000 / Double(frames)) {
        var flags = AudioUnitRenderActionFlags()
        XCTAssertEqual(render(&flags, &time, frames, 0, buffer.mutableAudioBufferList, nil), noErr)
        time.mSampleTime += Double(frames)
        usleep(5333)                                   // (real time: the engine's on its clock)
      }
    }
    run(seconds: 1.0)

    // Out: switch 1 pressed, its CC 20 out the plugin's MIDI output.
    lock.lock(); out = []; lock.unlock()
    IcapEngine.shared.setSwitch(0, down: true); run(seconds: 0.1)
    IcapEngine.shared.setSwitch(0, down: false); run(seconds: 0.2)
    lock.lock(); let sent = out; lock.unlock()
    XCTAssertTrue(sent.contains { $0.count == 3 && $0[0] & 0xF0 == 0xB0 && $0[1] == 20 }, "\(sent)")
    XCTAssertFalse(sent.contains { $0.count > 1 && $0[0] == 0xF0 && $0[1] == 0x7D }, "our SysEx never to the host")

    // In: a HELLO scheduled by the host, answered to the editor.
    let hello = EngineTests().frame(cmd: 0x01, seq: 3)
    hello.withUnsafeBufferPointer { _ = schedule(AUEventSampleTimeImmediate, 0, $0.count, $0.baseAddress!) }
    run(seconds: 0.1)
    lock.lock(); let heard = editor; lock.unlock()
    XCTAssertTrue(heard.contains { $0.count > 6 && $0[4] == 0x41 && $0[5] == 3 }, "\(heard.count) frames")

    // The host's project: what it saves boots back.
    let state = au.fullState
    XCTAssertNotNil(state?["icapn.config"] as? Data)
    au.fullState = state
    run(seconds: 0.3)
    XCTAssertEqual(IcapEngine.shared.fault, "")
    XCTAssertEqual(IcapEngine.shared.store().config, state?["icapn.config"] as? Data)
  }
}

func fourCC(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
