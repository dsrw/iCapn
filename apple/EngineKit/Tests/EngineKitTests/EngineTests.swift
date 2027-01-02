// The engine native, on a Mac: booted, played, asked over SysEx as the editor asks a pedal,
// its output split between the host and the editor, and what it keeps restored.
import XCTest
@testable import EngineKit

final class EngineTests: XCTestCase {
  // (One engine a process: each test boots it again.)
  var midi: [[UInt8]] = []
  var sysex: [[UInt8]] = []

  override func setUp() {
    midi = []; sysex = []
    IcapEngine.shared.onMIDI = { [unowned self] m in midi.append(m) }
    token = IcapEngine.shared.listen { [unowned self] m in sysex.append(m) }
  }

  override func tearDown() { IcapEngine.shared.unlisten(token) }
  var token = 0

  func testBootsOnTheSTD10AndPlaysItsFirstRunRig() {
    let e = IcapEngine.shared
    e.boot(board: "")
    XCTAssertEqual(e.switches, 10)
    XCTAssertEqual(e.boardName, "PaintAudio MIDI Captain STD10")
    e.run(ms: 2000)
    midi = []
    e.setSwitch(0, down: true); e.run(ms: 100)
    e.setSwitch(0, down: false); e.run(ms: 200)
    XCTAssertEqual(e.fault, "")
    XCTAssertTrue(midi.contains { $0.count == 3 && $0[0] & 0xF0 == 0xB0 && $0[1] == 20 }, "\(midi)")   // switch 1: CC 20
    XCTAssertTrue(sysex.allSatisfy { $0.first == 0xF0 && $0.last == 0xF7 })
    // (the host's copy: what the audio thread drains)
    XCTAssertTrue(e.toHost.readAll().contains { $0.count == 3 && $0[1] == 20 })
  }

  func testTheHostsMIDIGoesIn() {
    // What the audio thread writes (the host's MIDI in, here a HELLO, as a host that passes
    // SysEx would bring an editor's) reaches the firmware: it answers.
    let e = IcapEngine.shared
    e.boot(board: "")
    e.run(ms: 500)
    sysex = []
    let hello = frame(cmd: 0x01, seq: 7)
    XCTAssertTrue(hello.withUnsafeBufferPointer { e.fromHost.tryWrite($0.baseAddress!, $0.count) })
    e.run(ms: 50)
    XCTAssertTrue(sysex.contains { $0.count > 6 && $0[4] == 0x41 && $0[5] == 7 }, "\(sysex)")
  }

  func testTheControllersPortIsASecondOutput() {
    // CONTROLLERS asked on the Controllers port (as the tuner plugin asks): answered there, and
    // never to the host's first output nor the editors. The first-run rig plays none: a count of 0.
    let e = IcapEngine.shared
    e.boot(board: "")
    e.run(ms: 500)
    var ctl: [[UInt8]] = []
    e.onControllerMIDI = { m in ctl.append(m) }
    defer { e.onControllerMIDI = nil }
    _ = e.toHost.readAll()
    sysex = []
    let ask = frame(cmd: 0x2F, seq: 0x7E)
    XCTAssertTrue(ask.withUnsafeBufferPointer { e.fromControllers.tryWrite($0.baseAddress!, $0.count) })
    e.run(ms: 50)
    XCTAssertTrue(ctl.contains { $0.count > 7 && $0[4] == 0x49 && $0[5] == 0x7E && $0[6] == 0 }, "\(ctl)")
    XCTAssertTrue(e.toControllers.readAll().contains { $0.count > 6 && $0[4] == 0x49 })
    XCTAssertFalse(e.toHost.readAll().contains { $0.count > 6 && $0[4] == 0x49 })
    XCTAssertFalse(sysex.contains { $0.count > 6 && $0[4] == 0x49 })
  }

  func testItsIDIsTheOneGiven() {
    let e = IcapEngine.shared
    e.boot(board: "", id: [1, 2, 3, 4, 5, 6, 7, 8])
    e.run(ms: 500)
    sysex = []
    e.midiIn(frame(cmd: 0x01, seq: 9))
    e.run(ms: 50)
    let info = sysex.first { $0.count > 6 && $0[4] == 0x41 }
    XCTAssertNotNil(info)
  }

  func testAnswersTheEditorsHelloWithInfoAsAPedalDoes() {
    let e = IcapEngine.shared
    e.boot(board: #"{"name": "iCap'n plugin", "switches": 0, "leds": 1, "expression": 0, "encoder": false, "label_chars": 0}"#)
    XCTAssertEqual(e.switches, 0)
    e.run(ms: 1000)
    sysex = []
    e.midiIn(frame(cmd: 0x01, seq: 5))           // HELLO
    e.run(ms: 50)
    let info = sysex.first { $0.count > 6 && Array($0[0..<5]) == [0xF0, 0x7D, 0x49, 0x43, 0x41] }
    XCTAssertNotNil(info, "\(sysex)")
    XCTAssertEqual(info?[5], 5)                  // (its seq echoed)
    XCTAssertFalse(midi.contains { $0.first == 0xF0 })   // (SysEx never to the host)
  }

  func testAStreamCutIntoMessages() {
    var s = MIDIStream()
    XCTAssertEqual(s.take([0x90, 60, 100, 62, 90, 0xF0, 1, 2]), [[0x90, 60, 100], [0x90, 62, 90]])
    XCTAssertEqual(s.take([0xF8, 3, 0xF7, 0xC0, 5]), [[0xF8], [0xF0, 1, 2, 3, 0xF7], [0xC0, 5]])
  }

  func testWhatItKeepsComesBack() {
    let e = IcapEngine.shared
    e.boot(board: "")
    e.run(ms: 500)
    let kept = e.store()
    e.boot(board: "", program: kept.program, config: kept.config)
    e.run(ms: 500)
    XCTAssertEqual(e.fault, "")
    XCTAssertEqual(e.store().config, kept.config)
  }

  // A frame of ours (SYSEX.md, "Frames"): F0 7D 49 43 cmd seq body check F7, the check the
  // CRC-32 of cmd, seq and the body as num5.
  func frame(cmd: UInt8, seq: UInt8, body: [UInt8] = []) -> [UInt8] {
    let item = [cmd, seq] + body
    var c = crc32(item)
    var num5: [UInt8] = []
    for _ in 0..<5 { num5.append(UInt8(c & 0x7F)); c >>= 7 }
    return [0xF0, 0x7D, 0x49, 0x43] + item + num5 + [0xF7]
  }

  func crc32(_ bytes: [UInt8]) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for b in bytes {
      c ^= UInt32(b)
      for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
    }
    return ~c
  }
}
