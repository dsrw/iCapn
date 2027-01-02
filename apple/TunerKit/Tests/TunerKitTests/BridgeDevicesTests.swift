import XCTest
@testable import TunerKit

let MINILAB_GEAR = RigController(dialect: RigController.miniLab3, name: "MiniLab 3")
let MPK_GEAR = RigController(dialect: RigController.akai, name: "MPK mini IV")

/// The rule, as the editor has it (web/editor/app/main/pedal_connect.nim, `thru_by_default`).
final class RigMatchTests: XCTestCase {
  func testSquash() {
    XCTAssertEqual(RigMatch.squash("HX Stomp"), "hxstomp")
    XCTAssertEqual(RigMatch.squash("Minilab3 MCU/HUI"), "minilab3mcuhui")
    XCTAssertEqual(RigMatch.squash("iCap’n — Ünï 2"), "icapnn2", "ASCII letters and digits only")
  }

  func testThePortsOfTheRigsControllers() {
    XCTAssertTrue(RigMatch.matches(port: "Minilab3 MIDI", MINILAB_GEAR), "a MiniLab 3's: minilab3 in the port's name")
    XCTAssertTrue(RigMatch.matches(port: "Minilab3 MIDI", RigController(dialect: RigController.miniLab3, name: "My lab")))
    XCTAssertFalse(RigMatch.matches(port: "Minilab3 MIDI", RigController(dialect: RigController.akai, name: "My lab")))
    XCTAssertTrue(RigMatch.matches(port: "MPK mini IV MIDI Port", MPK_GEAR), "the gear's name in the port's")
    XCTAssertTrue(RigMatch.matches(port: "MPK mini Play 3", RigController(dialect: RigController.akai, name: "MPK")))
    XCTAssertTrue(RigMatch.matches(port: "MPKMINI4", RigController(dialect: RigController.akai, name: "mpk-mini 4")))
    XCTAssertFalse(RigMatch.matches(port: "AB Pads", RigController(dialect: RigController.akai, name: "AB")), "under 3 characters")
    XCTAssertFalse(RigMatch.matches(port: "MPK mini IV MIDI Port", RigController(dialect: RigController.akai, name: "Keys")))
    for port in ["Minilab3 DIN THRU", "Minilab3 MCU/HUI", "Minilab3 ALV", "MPK mini IV DIN", "MPK Thru", ""] {
      XCTAssertFalse(RigMatch.matches(port: port, MINILAB_GEAR), port)
      XCTAssertFalse(RigMatch.matches(port: port, RigController(dialect: RigController.akai, name: "MPK")), port)
    }
    XCTAssertEqual(RigMatch.controller(port: "Minilab3 MIDI", in: [MPK_GEAR, MINILAB_GEAR]), MINILAB_GEAR)
    XCTAssertNil(RigMatch.controller(port: "Keystation 49", in: [MPK_GEAR, MINILAB_GEAR]))
  }

  func testControllersFrames() throws {
    let q = PedalSysEx.controllersQuery()
    XCTAssertEqual(PedalSysEx.parse(q)?.cmd, PedalSysEx.cmdControllers)
    XCTAssertEqual(PedalSysEx.parse(q)?.body, [], "no body")
    let answer = PedalSysEx.controllersAnswer([MINILAB_GEAR, MPK_GEAR])
    let f = try XCTUnwrap(PedalSysEx.parse(answer))
    XCTAssertEqual(f.cmd, 0x49)
    XCTAssertEqual(f.body, [2, 1, 9] + Array("MiniLab 3".utf8) + [0, 11] + Array("MPK mini IV".utf8))
    XCTAssertEqual(PedalSysEx.parseControllers(f.body), [MINILAB_GEAR, MPK_GEAR])
    XCTAssertEqual(PedalSysEx.parseControllers([0]), [], "none")
    XCTAssertEqual(PedalSysEx.parseControllers([1, 0] + [1, 3] + Array("Lab".utf8)),
                   [RigController(dialect: 1, name: "Lab")], "how many as num2 (RIG_LIST's)")
    XCTAssertNil(PedalSysEx.parseControllers([]))
    XCTAssertNil(PedalSysEx.parseControllers([1, 1, 9] + Array("MiniLab".utf8)), "cut short")
    XCTAssertNil(PedalSysEx.parseControllers([1, 1, 3] + Array("Labs".utf8)), "more after it")
  }
}

/// The bridge's devices and modes on a pedal with its Controllers port (a fake MIDI layer).
final class BridgeDevicesTests: XCTestCase {
  var midi: FakeMIDI!
  var bridge: SysExBridge!
  var pedalFrames: [[UInt8]] = []

  override func setUp() {
    midi = FakeMIDI()
    midi.sources = [PEDAL, PEDAL_CONTROLLERS, MINILAB, MINILAB_MCU, MPK, KEYS, CUBASIS]
    midi.destinations = [PEDAL, PEDAL_CONTROLLERS, MINILAB, MINILAB_MCU, THRU, MPK, KEYS, CUBASIS]
    bridge = SysExBridge(layer: midi)
    pedalFrames = []
    bridge.onPedalFrame = { [unowned self] m, _ in self.pedalFrames.append(m) }
    bridge.start()
  }

  private func rig(_ controllers: [RigController], from port: BridgeEndpoint = PEDAL_CONTROLLERS) {
    midi.from(port, PedalSysEx.controllersAnswer(controllers))
  }

  func testThePedalsPorts() {
    XCTAssertTrue(PEDAL_CONTROLLERS.isControllersPort)
    XCTAssertFalse(PEDAL.isControllersPort, "\"Controller\" isn't \"Controllers\"")
    XCTAssertTrue(BridgeEndpoint(id: 1, name: "Port 2", hardware: true, device: 1, deviceName: "iCap'n MIDI Controller").isPedal,
                  "a port of the pedal's device")
    XCTAssertEqual(bridge.pedalControllerDestinations.map(\.name), [PEDAL_CONTROLLERS.name])
    XCTAssertEqual(bridge.pedalMainDestinations.map(\.name), [PEDAL.name])
    XCTAssertEqual(midi.queries(), [PEDAL_CONTROLLERS.name], "CONTROLLERS asked on the Controllers port")
    XCTAssertEqual(bridge.askControllers(), 1)
    XCTAssertEqual(midi.queries(), [PEDAL_CONTROLLERS.name])
    bridge.sendToPedal(PedalSysEx.pitchFrame((note: 40, cents: 1)))
    XCTAssertEqual(midi.taken().map(\.0), [PEDAL.name], "PITCH to the main port")
  }

  func testNoAnswerNothingMarkedAllNone() {
    XCTAssertNil(bridge.rig)
    XCTAssertEqual(bridge.devices.map(\.name), ["Keystation 49", "Minilab3", "MPK mini IV"], "a device each, by name")
    XCTAssertTrue(bridge.devices.allSatisfy { $0.mode == .none && !$0.inRig && !$0.chosen })
    XCTAssertEqual(bridge.devices.first { $0.name == "Minilab3" }?.ports.map(\.id).sorted(), [3, 7, 9], "its ports, thru too")
    midi.from(PEDAL_CONTROLLERS, INQUIRY)
    midi.from(MINILAB, ARTURIA_REPLY)
    midi.from(PEDAL_CONTROLLERS, [0x90, 36, 127])
    XCTAssertTrue(midi.taken().isEmpty, "None: nothing passed")
  }

  func testTheFirstModeFromTheRigThenKept() {
    var kept: [String: BridgeMode] = [:]
    bridge.onFirstMode = { kept[$0] = $1 }
    rig([MINILAB_GEAR])
    XCTAssertEqual(bridge.rig, [MINILAB_GEAR])
    XCTAssertEqual(bridge.devices.map(\.name), ["Minilab3", "Keystation 49", "MPK mini IV"], "the rig's first")
    XCTAssertEqual(bridge.devices.map(\.mode), [.sysEx, .none, .none], "the first: SysEx for the rig's, None for the rest")
    XCTAssertEqual(bridge.devices.map(\.chosen), [true, true, true], "each set, as a pick is")
    XCTAssertEqual(kept, ["Minilab3": .sysEx, "Keystation 49": BridgeMode.none, "MPK mini IV": BridgeMode.none], "and kept")
    XCTAssertEqual(bridge.devices[0].rigController, MINILAB_GEAR)
    // The rig changing moves no mode: the MPK now the rig's, marked, still None.
    rig([MINILAB_GEAR, MPK_GEAR], from: PEDAL)                       // (an answer on the main port reads the same)
    XCTAssertEqual(bridge.devices.map(\.name), ["Minilab3", "MPK mini IV", "Keystation 49"])
    XCTAssertEqual(bridge.devices.map(\.mode), [.sysEx, .none, .none])
    XCTAssertTrue(bridge.devices[1].inRig)
    // The owner picks: kept, whatever the rig says.
    bridge.chosen = ["Minilab3": .all, "Keystation 49": .sysEx, "MPK mini IV": .none]
    rig([])
    XCTAssertEqual(bridge.mode(of: "Minilab3"), .all)
    XCTAssertEqual(bridge.mode(of: "Keystation 49"), .sysEx)
    // The pedal gone: nothing marked; the modes as they were.
    rig([MPK_GEAR])
    midi.remove(PEDAL)
    midi.remove(PEDAL_CONTROLLERS)
    XCTAssertNil(bridge.rig)
    XCTAssertEqual(bridge.mode(of: "Minilab3"), .all)
    _ = midi.queries()
    midi.add(PEDAL)
    midi.add(PEDAL_CONTROLLERS)
    XCTAssertEqual(midi.queries().last, PEDAL_CONTROLLERS.name, "asked again when it's back")
  }

  func testAPedalThatStopsAnswering() {
    rig([MINILAB_GEAR])
    for _ in 0..<SysExBridge.unansweredLimit { bridge.askControllers() }
    XCTAssertEqual(bridge.rig, [MINILAB_GEAR], "still")
    bridge.askControllers()
    XCTAssertNil(bridge.rig, "asked \(SysExBridge.unansweredLimit) times with no answer: nothing marked")
    XCTAssertEqual(bridge.mode(of: "Minilab3"), .sysEx, "its mode kept")
    rig([MINILAB_GEAR])
    bridge.askControllers()
    XCTAssertEqual(bridge.rig, [MINILAB_GEAR])
  }

  func testSysEx() {
    bridge.chosen = ["Minilab3": .sysEx]
    midi.from(PEDAL_CONTROLLERS, ARTURIA_TEXT)
    XCTAssertEqual(midi.taken().map(\.0).sorted(), ["Minilab3 MCU/HUI", "Minilab3 MIDI"], "every port of it but the thru")
    midi.from(PEDAL_CONTROLLERS, [0x90, 36, 127, 0xB0, 1, 2])
    XCTAssertTrue(midi.taken().isEmpty, "SysEx only")
    midi.from(MINILAB, ARTURIA_REPLY)
    midi.from(MINILAB_MCU, ARTURIA_REPLY)
    XCTAssertEqual(midi.taken().map(\.0), [PEDAL_CONTROLLERS.name, PEDAL_CONTROLLERS.name], "to the Controllers port only")
    midi.from(MINILAB, [0xB0, 74, 12])
    XCTAssertTrue(midi.taken().isEmpty)
    midi.from(PEDAL, ARTURIA_TEXT)
    XCTAssertTrue(midi.taken().isEmpty, "the main port's SysEx isn't for the controllers")
    midi.from(MPK, AKAI_REPLY)
    XCTAssertTrue(midi.taken().isEmpty, "the MPK: None")
  }

  func testAll() {
    bridge.chosen = ["Minilab3": .all]
    // From the pedal's Controllers port: everything, to the MiniLab's own port (not its DAW port or thru).
    midi.from(PEDAL_CONTROLLERS, [0x90, 36, 127, 36, 0, 0xB0, 1, 2, 0xF8, 0xC0, 5])
    XCTAssertEqual(midi.taken().map(\.0), Array(repeating: "Minilab3 MIDI", count: 5))
    midi.from(PEDAL_CONTROLLERS, [0x99, 36])
    midi.from(PEDAL_CONTROLLERS, [127])
    XCTAssertEqual(midi.taken().map(\.1), [[0x99, 36, 127]], "a message split across packets: whole")
    midi.from(PEDAL_CONTROLLERS, ARTURIA_TEXT)
    XCTAssertEqual(midi.taken().map(\.0).sorted(), ["Minilab3 MCU/HUI", "Minilab3 MIDI"], "SysEx as in SysEx")
    let long: [UInt8] = [0xF0, 0x00, 0x20, 0x6B] + (0..<300).map { UInt8($0 % 128) } + [0xF7]
    midi.from(PEDAL_CONTROLLERS, Array(long[0..<100]))
    midi.from(PEDAL_CONTROLLERS, [0xF8])                                 // (the clock inside it: passed, on its own)
    midi.from(PEDAL_CONTROLLERS, Array(long[100...]))
    XCTAssertEqual(midi.taken().filter { $0.0 == "Minilab3 MIDI" }.map(\.1), [[0xF8], long])
    // Ours never.
    midi.from(PEDAL_CONTROLLERS, TUNER_OPEN)
    midi.from(PEDAL, TUNER_OPEN)
    midi.from(PEDAL_CONTROLLERS, [0xF0, 0x7D, 0x01, 0xF7])
    XCTAssertTrue(midi.taken().isEmpty, "F0 7D: not to other gear")
    XCTAssertEqual(pedalFrames.filter { $0 == TUNER_OPEN }.count, 2, "TUNER read from either port")
    // The main port: not the controllers' traffic.
    midi.from(PEDAL, [0x90, 60, 100, 0xB0, 7, 100])
    XCTAssertTrue(midi.taken().isEmpty)
    // From the MiniLab: everything to the Controllers port, from its own port (its DAW port: SysEx only).
    midi.from(MINILAB, [0xB0, 74, 12, 74, 13, 0x99, 36, 127])
    XCTAssertEqual(midi.taken().map { [$0.0: $0.1] }, [[PEDAL_CONTROLLERS.name: [0xB0, 74, 12]],
                                                        [PEDAL_CONTROLLERS.name: [0xB0, 74, 13]],
                                                        [PEDAL_CONTROLLERS.name: [0x99, 36, 127]]], "running status given its status")
    midi.from(MINILAB_MCU, [0x90, 94, 127])
    XCTAssertTrue(midi.taken().isEmpty)
    midi.from(MINILAB, ARTURIA_REPLY)
    XCTAssertEqual(midi.taken().map(\.0), [PEDAL_CONTROLLERS.name])
    // Other devices as they are.
    midi.from(KEYS, [0x90, 60, 100])
    midi.from(CUBASIS, [0x90, 60, 100])
    XCTAssertTrue(midi.taken().isEmpty)
    XCTAssertGreaterThan(bridge.counts.forwarded, 10)
  }

  /// A pedal with one port (older firmware, the Mate): its one port has the controllers' traffic.
  func testAPedalWithOnePort() {
    midi.remove(PEDAL_CONTROLLERS)
    midi.add(MATE)
    _ = midi.queries()
    XCTAssertEqual(bridge.pedalControllerDestinations.map(\.name), [PEDAL.name, MATE.name])
    XCTAssertEqual(bridge.askControllers(), 2)
    XCTAssertEqual(midi.queries(), [PEDAL.name, MATE.name], "CONTROLLERS on the one port")
    bridge.chosen = ["Minilab3": .all, "MPK mini IV": .sysEx]
    midi.from(PEDAL, [0x90, 36, 127])
    XCTAssertEqual(midi.taken().map(\.0), ["Minilab3 MIDI"])
    midi.from(PEDAL, INQUIRY)
    XCTAssertEqual(midi.taken().map(\.0).sorted(), ["MPK mini IV MIDI Port", "Minilab3 MCU/HUI", "Minilab3 MIDI"])
    midi.from(MINILAB, [0xB0, 74, 12])
    XCTAssertEqual(midi.taken().map(\.0), [PEDAL.name, MATE.name])
    midi.from(MPK, [0x99, 36, 127])
    XCTAssertTrue(midi.taken().isEmpty)
    bridge.sendToPedal(PedalSysEx.pitchFrame(nil))
    XCTAssertEqual(midi.taken().map(\.0), [PEDAL.name, MATE.name], "PITCH: both, as before")
  }
}

/// The modes the owner picks, kept by the hub by device name, for every instance.
final class BridgeHubModesTests: XCTestCase {
  final class Unit: BridgeHubClient { func pedalTuner(_ open: Bool) {}; var audioCycles = 0 }

  func testKeptByName() {
    let suite = "icapn-bridge-test-\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let midi = FakeMIDI()
    midi.sources = [PEDAL_CONTROLLERS, MINILAB, MPK]
    midi.destinations = [PEDAL_CONTROLLERS, MINILAB, MPK]
    let hub = BridgeHub(layer: midi, defaults: defaults)
    let unit = Unit()
    hub.attach(unit)
    midi.from(PEDAL_CONTROLLERS, PedalSysEx.controllersAnswer([MINILAB_GEAR]))
    XCTAssertEqual(hub.devices.map(\.mode), [.sysEx, .none])
    XCTAssertEqual(defaults.dictionary(forKey: "bridgeModes") as? [String: String], ["MPK mini IV": "none", "Minilab3": "sysex"],
                   "each device's first mode kept")
    hub.setMode(.all, for: "MPK mini IV")
    XCTAssertEqual(hub.devices.map(\.mode), [.sysEx, .all])
    XCTAssertEqual(defaults.dictionary(forKey: "bridgeModes") as? [String: String], ["MPK mini IV": "all", "Minilab3": "sysex"])

    // Another instance's hub (the plugin loaded again): the same, though the rig's changed.
    hub.detach(unit)
    let midi2 = FakeMIDI()
    midi2.sources = midi.sources
    midi2.destinations = midi.destinations
    let again = BridgeHub(layer: midi2, defaults: defaults)
    again.attach(unit)
    XCTAssertEqual(again.devices.map(\.mode), [.sysEx, .all], "not in the rig (the pedal hasn't said), as picked")
    midi2.from(PEDAL_CONTROLLERS, PedalSysEx.controllersAnswer([]))
    XCTAssertEqual(again.devices.map(\.chosen), [true, true])
    XCTAssertEqual(again.devices.map(\.mode), [.sysEx, .all])
    again.detach(unit)
  }

  func testAskedEverySoOften() {
    let saved = BridgeHub.pollSeconds
    BridgeHub.pollSeconds = 0.05
    defer { BridgeHub.pollSeconds = saved }
    let midi = FakeMIDI()
    midi.sources = [PEDAL]
    midi.destinations = [PEDAL]
    let hub = BridgeHub(layer: midi, defaults: UserDefaults(suiteName: "icapn-bridge-test-\(UUID())")!)
    let unit = Unit()
    hub.attach(unit)
    XCTAssertEqual(midi.queries(), [PEDAL.name], "when it's found")
    let until = Date().addingTimeInterval(2)
    var asked = 0
    while Date() < until && asked < 2 { usleep(20_000); asked += midi.queries().count }
    XCTAssertGreaterThanOrEqual(asked, 2, "and again while it runs")
    hub.detach(unit)
    _ = midi.queries()
    usleep(200_000)
    XCTAssertTrue(midi.queries().isEmpty, "stopped: not asked")
  }
}

final class MIDIStreamTests: XCTestCase {
  private func messages(_ pieces: [[UInt8]]) -> [[UInt8]] {
    var s = MIDIStream(), out: [[UInt8]] = []
    for p in pieces { s.feed(p) { out.append($0) } }
    return out
  }

  func testWholeMessages() {
    XCTAssertEqual(messages([[0x90, 60, 100, 61, 0, 0xC0, 5, 6, 0xD0, 9, 0xE0, 0, 64]]),
                   [[0x90, 60, 100], [0x90, 61, 0], [0xC0, 5], [0xC0, 6], [0xD0, 9], [0xE0, 0, 64]], "running status")
    XCTAssertEqual(messages([[0xB0], [7], [100, 8], [1]]), [[0xB0, 7, 100], [0xB0, 8, 1]], "across pieces")
    XCTAssertEqual(messages([[0xF2, 1, 2, 0xF1, 3, 0xF6, 0xF3, 4]]), [[0xF2, 1, 2], [0xF1, 3], [0xF6], [0xF3, 4]])
    XCTAssertEqual(messages([[0xF2, 1, 2, 5, 6]]), [[0xF2, 1, 2]], "no running status after system common")
    XCTAssertEqual(messages([[0x90, 60, 0xF8, 100]]), [[0xF8], [0x90, 60, 100]], "real-time anywhere, on its own")
    XCTAssertEqual(messages([[60, 100, 0xF7, 0x90, 1, 2]]), [[0x90, 1, 2]], "data with no status: dropped")
    XCTAssertEqual(messages([[0xF0, 1, 0xF8, 2, 0xF7]]), [[0xF8], [0xF0, 1, 2, 0xF7]])
    XCTAssertEqual(messages([[0xF0, 1, 2, 0x90, 60, 100]]), [[0x90, 60, 100]], "SysEx cut short: dropped, the status read")
    XCTAssertEqual(messages([[0x90, 60, 100, 0xF0, 1, 0xF7, 61, 0]]), [[0x90, 60, 100], [0xF0, 1, 0xF7]],
                   "SysEx ends running status")
  }

  func testUMPForOtherMessages() {
    for m: [UInt8] in [[0x90, 60, 100], [0xC3, 5], [0xE0, 1, 64], [0xF8], [0xF2, 1, 2], [0xF1, 3]] {
      let w = UMP.message(m)
      XCTAssertEqual(w.count, 1)
      XCTAssertEqual(UMP.bytes(w), m, PedalSysEx.hex(m))
    }
    XCTAssertEqual(UMP.message([0x90, 60, 100]), [0x2090_3C64])
    XCTAssertEqual(UMP.message([0xF8]), [0x10F8_0000])
    XCTAssertEqual(UMP.message(INQUIRY), [], "SysEx: UMP.sysEx")
  }
}
