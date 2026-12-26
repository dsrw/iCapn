import XCTest
@testable import TunerKit

/// A MIDI layer with no MIDI: endpoints the test puts there, what's sent kept.
final class FakeMIDI: BridgeMIDI {
  var sources: [BridgeEndpoint] = []
  var destinations: [BridgeEndpoint] = []
  var connected = Set<EndpointID>()
  var sent: [(EndpointID, [UInt8])] = []
  var startStatus = BridgeStartStatus(client: 0, input: 0, output: 0)
  weak var events: BridgeMIDIEvents?
  private let lock = NSLock()

  func start(_ events: BridgeMIDIEvents) {
    self.events = events
    events.midiStarted(startStatus)
  }
  func stop() { connected = [] }
  func connect(_ source: EndpointID) -> Int32 { connected.insert(source); return 0 }
  func disconnect(_ source: EndpointID) { connected.remove(source) }
  func send(_ message: [UInt8], to destination: EndpointID) -> Int32 {
    guard destinations.contains(where: { $0.id == destination }) else { return -10832 }   // kMIDIObjectNotFound
    lock.lock(); sent.append((destination, message)); lock.unlock()
    return 0
  }

  /// What's been sent since the last call, by destination name.
  func taken() -> [(String, [UInt8])] {
    lock.lock(); defer { lock.unlock() }
    let out = sent.map { s in (destinations.first { $0.id == s.0 }?.name ?? "?", s.1) }
    sent = []
    return out
  }

  func from(_ e: BridgeEndpoint, _ bytes: [UInt8]) { events?.midiReceived(bytes, from: e.id, at: 0) }

  func add(_ e: BridgeEndpoint, source: Bool = true, destination: Bool = true) {
    if source { sources.append(e) }
    if destination { destinations.append(e) }
    events?.midiChanged()
  }

  func remove(_ e: BridgeEndpoint) {
    sources.removeAll { $0.id == e.id }
    destinations.removeAll { $0.id == e.id }
    events?.midiChanged()
  }
}

let PEDAL = BridgeEndpoint(id: 1, name: "iCap'n MIDI Controller", hardware: true)
let MATE = BridgeEndpoint(id: 2, name: "Midi Mate     usb_midi.ports[0]", hardware: true)
let MINILAB = BridgeEndpoint(id: 3, name: "Minilab3 MIDI", hardware: true)
let MPK = BridgeEndpoint(id: 4, name: "MPK mini IV MIDI Port", hardware: true)
let CUBASIS = BridgeEndpoint(id: 5, name: "Cubasis 3", hardware: false)          // another app's virtual port
let NETWORK = BridgeEndpoint(id: 6, name: "Session 1", hardware: false)          // the network session
let THRU = BridgeEndpoint(id: 7, name: "Minilab3 DIN THRU", hardware: true)      // the MiniLab's MIDI out jack

// tuner_frame(true) as the firmware makes it (sysex/codec.nim)
let TUNER_OPEN: [UInt8] = [240, 125, 73, 67, 72, 0, 1, 124, 107, 60, 54, 15, 247]
let INQUIRY = PedalSysEx.deviceInquiry
let ARTURIA_TEXT: [UInt8] = [0xF0, 0x00, 0x20, 0x6B, 0x7F, 0x42, 0x04, 0x02, 0x60, 0x01, 0x48, 0x69, 0x00, 0xF7]
let AKAI_REPLY: [UInt8] = [0xF0, 0x7E, 0x00, 0x06, 0x02, 0x47, 0x5A, 0x00, 0x19, 0x00, 0x01, 0x00, 0x00, 0x00, 0xF7]
let ARTURIA_REPLY: [UInt8] = [0xF0, 0x7E, 0x7F, 0x06, 0x02, 0x00, 0x20, 0x6B, 0x02, 0x00, 0x04, 0x04, 0x01, 0x00, 0x00, 0x00, 0xF7]

final class SysExBridgeTests: XCTestCase {
  var midi: FakeMIDI!
  var bridge: SysExBridge!
  var pedalFrames: [[UInt8]] = []

  override func setUp() {
    midi = FakeMIDI()
    midi.sources = [PEDAL, MINILAB, MPK, CUBASIS, NETWORK]
    midi.destinations = [PEDAL, MINILAB, MPK, CUBASIS, NETWORK, THRU]
    bridge = SysExBridge(layer: midi)
    pedalFrames = []
    bridge.onPedalFrame = { [unowned self] m, _ in self.pedalFrames.append(m) }
    bridge.start()
  }

  func testEverySourceListenedTo() {
    XCTAssertEqual(bridge.status, BridgeStartStatus(client: 0, input: 0, output: 0))
    XCTAssertEqual(midi.connected, Set([1, 3, 4, 5, 6]))
  }

  func testThePedalsOwnFramesGoNowhere() {
    midi.from(PEDAL, TUNER_OPEN)
    midi.from(PEDAL, PedalSysEx.frame(cmd: 0x41, seq: 3, body: [16, 0, 8]))      // an INFO
    midi.from(PEDAL, [0xF0, 0x7D, 0x01, 0x02, 0xF7])                              // 7D, not even a frame of ours
    XCTAssertTrue(midi.taken().isEmpty, "ours: not to other gear")
    XCTAssertEqual(pedalFrames.count, 3, "handed to the plugin")
    XCTAssertEqual(pedalFrames.first, TUNER_OPEN)
  }

  func testADeviceInquiryFromThePedalGoesToAllOtherHardware() {
    midi.from(PEDAL, INQUIRY)
    let sent = midi.taken()
    XCTAssertEqual(sent.map(\.0), ["Minilab3 MIDI", "MPK mini IV MIDI Port"], "not back to the pedal, not to virtual or thru ports")
    XCTAssertTrue(sent.allSatisfy { $0.1 == INQUIRY })
    midi.from(PEDAL, ARTURIA_TEXT)
    XCTAssertEqual(midi.taken().map(\.1), [ARTURIA_TEXT, ARTURIA_TEXT])
    XCTAssertEqual(bridge.counts.forwarded, 4)
  }

  func testRepliesGoToThePedal() {
    midi.add(MATE)                                                          // the radio's Mate: the pedal too
    midi.from(MINILAB, ARTURIA_REPLY)
    midi.from(MPK, AKAI_REPLY)
    let sent = midi.taken()
    XCTAssertEqual(sent.map(\.0), ["iCap'n MIDI Controller", "Midi Mate     usb_midi.ports[0]",
                                   "iCap'n MIDI Controller", "Midi Mate     usb_midi.ports[0]"])
    XCTAssertEqual(sent.map(\.1), [ARTURIA_REPLY, ARTURIA_REPLY, AKAI_REPLY, AKAI_REPLY])
    midi.from(MATE, INQUIRY)                                                // nor from one of the pedal's ports to the other
    XCTAssertEqual(midi.taken().map(\.0), ["Minilab3 MIDI", "MPK mini IV MIDI Port"])
  }

  func testNotesAndCCsAreNeverForwarded() {
    midi.from(PEDAL, [0x90, 60, 100, 0x80, 60, 0, 0xB0, 7, 100, 0xC0, 5, 0xE0, 0, 64, 0xF8, 0xFA])
    midi.from(MINILAB, [0x99, 36, 127, 36, 0, 0xB0, 74, 12])                     // (running status too)
    midi.from(CUBASIS, [0x90, 64, 90])
    XCTAssertTrue(midi.taken().isEmpty)
    XCTAssertEqual(bridge.counts.otherBytes, 16 + 8 + 3)
    // Clock inside a SysEx message: the message goes, the clock doesn't.
    midi.from(PEDAL, [0xF0, 0x7E, 0xF8, 0x7F, 0x06, 0xF8, 0x01, 0xF7])
    XCTAssertEqual(midi.taken().map(\.1), [INQUIRY, INQUIRY])
    // A status byte cutting a message short: dropped, and what follows is read as usual.
    midi.from(MINILAB, [0xF0, 0x00, 0x20, 0x90, 60, 100])
    XCTAssertTrue(midi.taken().isEmpty)
  }

  func testSplitSysExIsPutBackTogether() {
    let long: [UInt8] = [0xF0, 0x00, 0x20, 0x6B] + (0..<600).map { UInt8($0 % 128) } + [0xF7]
    var at = 0, k = 1
    while at < long.count {                                    // in pieces of 1, 2, 3, ... bytes
      let n = min(k, long.count - at)
      midi.from(PEDAL, Array(long[at..<(at + n)]))
      at += n; k += 1
      if at < long.count { XCTAssertTrue(midi.taken().isEmpty, "not before it's whole") }
    }
    XCTAssertEqual(midi.taken().map(\.1), [long, long])
    // Two sources' pieces interleaved: each its own.
    midi.from(MINILAB, [0xF0, 0x7E, 0x7F, 0x06])
    midi.from(MPK, [0xF0, 0x7E, 0x00])
    midi.from(MINILAB, [0x02, 0x00, 0x20, 0x6B, 0x02, 0x00, 0x04, 0x04, 0x01, 0x00, 0x00, 0x00, 0xF7])
    midi.from(MPK, [0x06, 0x02, 0x47, 0x5A, 0x00, 0x19, 0x00, 0x01, 0x00, 0x00, 0x00, 0xF7])
    XCTAssertEqual(midi.taken().map(\.1), [ARTURIA_REPLY, AKAI_REPLY])
    // Through UMP, as CoreMIDI gives it: start, continues, end, across event lists.
    let words = UMP.sysEx(ARTURIA_REPLY)
    for w in stride(from: 0, to: words.count, by: 2) { midi.from(MINILAB, UMP.bytes(Array(words[w..<(w + 2)]))) }
    XCTAssertEqual(midi.taken().map(\.1), [ARTURIA_REPLY])
  }

  func testEndpointsComeAndGo() {
    midi.remove(MINILAB)
    XCTAssertFalse(midi.connected.contains(MINILAB.id))
    midi.from(PEDAL, INQUIRY)
    XCTAssertEqual(midi.taken().map(\.0), ["MPK mini IV MIDI Port"])
    midi.from(MINILAB, ARTURIA_REPLY)                              // (gone: nothing comes from it, and nothing's taken)
    XCTAssertTrue(midi.taken().isEmpty)
    midi.add(MINILAB)                                              // replugged
    XCTAssertTrue(midi.connected.contains(MINILAB.id))
    midi.from(PEDAL, INQUIRY)
    XCTAssertEqual(midi.taken().map(\.0), ["MPK mini IV MIDI Port", "Minilab3 MIDI"])
    // Half a message, then unplugged: it's not glued to what comes after the replug.
    midi.from(MINILAB, [0xF0, 0x00, 0x20, 0x6B, 0x01])
    midi.remove(MINILAB)
    midi.add(MINILAB)
    midi.from(MINILAB, [0x02, 0xF7])
    XCTAssertTrue(midi.taken().isEmpty)
    // The pedal unplugged: replies have nowhere to go.
    midi.remove(PEDAL)
    midi.from(MPK, AKAI_REPLY)
    XCTAssertTrue(midi.taken().isEmpty)
    midi.add(PEDAL)
    midi.from(MPK, AKAI_REPLY)
    XCTAssertEqual(midi.taken().map(\.0), ["iCap'n MIDI Controller"])
  }

  func testOtherAppsAndTheNetworkAreNotBridged() {
    midi.from(CUBASIS, ARTURIA_REPLY)
    midi.from(NETWORK, AKAI_REPLY)
    XCTAssertTrue(midi.taken().isEmpty)
  }

  func testOffItOnlyListens() {
    bridge.forwarding = false
    midi.from(PEDAL, INQUIRY)
    midi.from(MPK, AKAI_REPLY)
    XCTAssertTrue(midi.taken().isEmpty)
    XCTAssertEqual(bridge.counts.sysExIn, 2)
    bridge.forwarding = true
    midi.from(PEDAL, INQUIRY)
    XCTAssertEqual(midi.taken().count, 2)
  }

  func testStoppedItDoesNothing() {
    bridge.stop()
    midi.from(PEDAL, INQUIRY)
    XCTAssertTrue(midi.taken().isEmpty)
    XCTAssertTrue(bridge.sources.isEmpty)
  }

  func testThePedalByName() {
    for n in ["iCap'n MIDI Controller", "iCap’n MIDI Controller", "ICAPN", "Midi Mate     usb_midi.ports[0]", "MIDI Mate"] {
      XCTAssertTrue(BridgeEndpoint.isPedalName(n), n)
    }
    for n in ["Minilab3 MIDI", "MPK mini IV", "Ultimate Keys", "Session 1", "Mate"] {
      XCTAssertFalse(BridgeEndpoint.isPedalName(n), n)
    }
  }
}

final class UMPTests: XCTestCase {
  func testSysExBothWays() {
    for n in 0...20 {
      let m: [UInt8] = [0xF0] + (0..<n).map { UInt8($0 + 1) } + [0xF7]
      let w = UMP.sysEx(m)
      XCTAssertEqual(w.count, 2 * max(1, (n + 5) / 6), "\(n) bytes")
      XCTAssertEqual(UMP.bytes(w), m, "\(n) bytes")
    }
  }

  func testMIDI1Messages() {
    XCTAssertEqual(UMP.bytes([0x2090_3C64]), [0x90, 0x3C, 0x64])                 // note on
    XCTAssertEqual(UMP.bytes([0x20C0_0500]), [0xC0, 0x05])                       // program change: one data byte
    XCTAssertEqual(UMP.bytes([0x10F8_0000, 0x10F2_0102]), [0xF8, 0xF2, 0x01, 0x02])
    XCTAssertEqual(UMP.bytes([0x4090_3C00, 0x8000_0000]), [], "MIDI 2.0's: nothing")
    // A complete SysEx (F0 7E 7F 06 01 F7): status 0, 4 bytes.
    XCTAssertEqual(UMP.bytes([0x3004_7E7F, 0x0601_0000]), INQUIRY)
  }

  func testRunsStayUnder256Bytes() {
    let m: [UInt8] = [0xF0] + [UInt8](repeating: 0x11, count: 1198) + [0xF7]     // the longest frame the pedal takes
    let runs = UMP.sysExRuns(m)
    XCTAssertTrue(runs.allSatisfy { $0.count / 2 * 6 <= 252 })
    XCTAssertEqual(UMP.bytes(runs.flatMap { $0 }), m)
    var s = SysExStream(), whole: [[UInt8]] = []
    for r in runs { s.feed(UMP.bytes(r)) { whole.append($0) } }
    XCTAssertEqual(whole, [m])
  }
}

final class BridgeMonitorTests: XCTestCase {
  func testOurFramesAsTheFirmwareMakesThem() {
    XCTAssertEqual(PedalSysEx.frame(cmd: PedalSysEx.cmdTuner, seq: 0, body: [1]), TUNER_OPEN)
    XCTAssertEqual(PedalSysEx.parse(TUNER_OPEN)?.cmd, PedalSysEx.cmdTuner)
    var garbled = TUNER_OPEN
    garbled[6] = 0
    XCTAssertNil(PedalSysEx.parse(garbled))
  }

  func testTheTest() throws {
    let midi = FakeMIDI()
    midi.sources = [PEDAL, MINILAB, CUBASIS]
    midi.destinations = [PEDAL, MINILAB, MPK, CUBASIS, THRU]
    let defaults = UserDefaults(suiteName: "icapn-bridge-test-\(UUID())")!
    let hub = BridgeHub(layer: midi, defaults: defaults)
    final class Unit: BridgeHubClient {
      var tuner: [Bool] = []
      func pedalTuner(_ open: Bool) { tuner.append(open) }
      var audioCycles = 0
    }
    let unit = Unit()
    hub.attach(unit)
    XCTAssertTrue(hub.bridge.isRunning, "on by default")
    hub.runTest()
    let sent = midi.taken()
    XCTAssertEqual(sent.filter { $0.1 == INQUIRY }.map(\.0), ["iCap'n MIDI Controller", "Minilab3 MIDI", "MPK mini IV MIDI Port"],
                   "a Device Inquiry to each hardware destination")
    let hello = sent.filter { $0.1 != INQUIRY }
    XCTAssertEqual(hello.map(\.0), ["iCap'n MIDI Controller"])
    XCTAssertEqual(PedalSysEx.parse(hello[0].1)?.cmd, PedalSysEx.cmdHello)

    // The answers.
    var body = [UInt8](repeating: 0, count: 84)
    body[0] = 16; body[35] = 0; body[36] = 9; body[37] = 2
    body += [3] + Array("abc".utf8) + Array("iCap'n".utf8)
    midi.from(PEDAL, PedalSysEx.frame(cmd: PedalSysEx.cmdInfo, seq: 0x33, body: body))
    midi.from(MINILAB, ARTURIA_REPLY)
    midi.from(PEDAL, TUNER_OPEN)
    let replies = hub.monitor.replies
    XCTAssertEqual(replies.map(\.port), ["iCap'n MIDI Controller", "Minilab3 MIDI"])
    XCTAssertEqual(replies[0].text, "INFO: \"iCap'n\", protocol 16, firmware 0.9.2, build 0, rig \"abc\"")
    XCTAssertTrue(replies[1].text.contains("Arturia (00 20 6B)"), replies[1].text)
    XCTAssertEqual(unit.tuner, [true], "TUNER from the pedal reaches the plugin")

    unit.audioCycles = 500
    hub.monitor.beat()
    let beat = try XCTUnwrap(hub.monitor.lines.last)
    XCTAssertTrue(beat.contains("SysEx in 3 (from the pedal 2)"), beat)
    XCTAssertTrue(beat.contains("audio 500 cycles"), beat)
    let text = hub.monitor.text()
    XCTAssertTrue(text.contains("Device Inquiry to Minilab3 MIDI: sent"), text)
    XCTAssertTrue(text.contains("Cubasis 3 (not hardware: not bridged)"), text)
    XCTAssertTrue(text.contains("no Device Inquiry to Minilab3 DIN THRU"), text)

    XCTAssertEqual(midi.taken().map(\.0), ["iCap'n MIDI Controller"], "the MiniLab's reply passed on to the pedal")
    hub.monitor.sayHello()
    let hello2 = midi.taken()
    XCTAssertEqual(hello2.map(\.0), ["Minilab3 MIDI"], "screen text to the MiniLab only")
    XCTAssertEqual(Array(hello2[0].1.prefix(10)), [0xF0, 0x00, 0x20, 0x6B, 0x7F, 0x42, 0x04, 0x02, 0x60, 0x01])
    hub.enabled = false
    XCTAssertTrue(hub.bridge.isRunning, "off, but the test's running: it listens")
    midi.from(PEDAL, INQUIRY)
    XCTAssertTrue(midi.taken().isEmpty, "off: nothing passed on")
    hub.detach(unit)
    XCTAssertFalse(hub.bridge.isRunning, "no plugin loaded: stopped")
  }

  func testOffAndNoTestItDoesntRun() {
    let midi = FakeMIDI()
    let defaults = UserDefaults(suiteName: "icapn-bridge-test-\(UUID())")!
    defaults.set(false, forKey: "bridge")
    let hub = BridgeHub(layer: midi, defaults: defaults)
    final class Unit: BridgeHubClient { func pedalTuner(_ open: Bool) {}; var audioCycles = 0 }
    let unit = Unit()
    hub.attach(unit)
    XCTAssertFalse(hub.bridge.isRunning)
    hub.enabled = true
    XCTAssertTrue(hub.bridge.isRunning)
  }
}
