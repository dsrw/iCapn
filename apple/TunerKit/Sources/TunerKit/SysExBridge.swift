// The bridge (TUNER.md, "The bridge"; apple/README.md): what the plugin passes
// between the pedal and the other gear on the same iPhone or iPad, with a CoreMIDI
// client of its own, for hosts that drop SysEx (Cubasis). Each device has a mode
// (BridgeDevices.swift), kept by its name:
//
// - None: nothing passed (the host carries it);
// - SysEx: SysEx only, both ways: the pedal's Device Inquiry, a controller's screen text,
//   popups and pad colors (Arturia's F0 00 20 6B, Akai's F0 47), and the replies;
// - All: every message, both ways, for a device the host routes nothing of.
//
// The rig's controllers (the pedal's CONTROLLERS answer) start at SysEx, the rest at None.
// What's passed is between the device and the pedal's Controllers port ("iCap'n
// Controllers": the pedal's controller traffic, cable 1), or, on a pedal with one port
// (older firmware, the radio's Mate), that port. Our own frames (F0 7D: SYSEX.md) never
// go to other gear; the bridge reads them from every port of the pedal: TUNER, and the
// CONTROLLERS answer.
//
// A host that passes SysEx itself (AUM, if routed so) gets each message there twice:
// harmless (a Device Inquiry answered twice, the same screen text drawn twice).
// Other apps' virtual ports, the network session and the IAC bus are never
// sources or destinations of the bridge: only hardware (a CoreMIDI device's
// entity). Nor a controller's thru port ("Minilab3 DIN THRU": its MIDI out jack,
// on to whatever's plugged in there, not the controller). The MIDI itself is behind
// `BridgeMIDI` (CoreMIDILayer.swift for CoreMIDI), so the rules are tested with a fake one.

import Foundation

public typealias EndpointID = Int32     // CoreMIDI's unique ID: an endpoint's, kept across a replug

/// A source or a destination.
public struct BridgeEndpoint: Equatable, Hashable {
  public var id: EndpointID
  public var name: String
  /// Part of a device (USB, Bluetooth): not another app's virtual port, the network session or the IAC bus.
  public var hardware: Bool
  /// The device it's part of (its unique ID; the endpoint's own for a virtual one) and the device's name.
  public var device: EndpointID
  public var deviceName: String

  public init(id: EndpointID, name: String, hardware: Bool, device: EndpointID? = nil, deviceName: String? = nil) {
    self.id = id; self.name = name; self.hardware = hardware
    self.device = device ?? id; self.deviceName = deviceName ?? name
  }

  /// The pedal: its USB ports ("iCap'n MIDI Controller", csource/usb_descriptors.c, as the
  /// editor's `pedal.js` finds it, and "iCap'n Controllers"), or the radio's Mate ("Midi Mate").
  public var isPedal: Bool { BridgeEndpoint.isPedalName(name) || BridgeEndpoint.isPedalName(deviceName) }

  /// The pedal's Controllers port (cable 1): what it sends the rig's controllers, and hears from them.
  public var isControllersPort: Bool { isPedal && RigMatch.squash(name).contains("controllers") }

  /// A thru port ("Minilab3 DIN THRU"): what's sent there goes out the device's MIDI jack, to other gear.
  public var isThru: Bool { name.lowercased().contains("thru") }

  /// A controller's port for something else (a DAW's MCU/HUI, Arturia's ALV, a DIN jack): SysEx
  /// goes there as to its other ports, but in All nothing else does, nor comes from it.
  public var isSidePort: Bool { RigMatch.elsewhere.contains { RigMatch.squash(name).contains($0) } }

  /// Other gear: hardware, not the pedal.
  public var isGear: Bool { hardware && !isPedal }

  /// What the bridge sends other gear's messages to: hardware, not the pedal, not a thru port.
  public var isOtherGear: Bool { isGear && !isThru }

  public static func isPedalName(_ name: String) -> Bool {
    let n = name.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
    return n.contains("icap'n") || n.contains("icapn") || n.range(of: #"midi\s*mate"#, options: .regularExpression) != nil
  }
}

/// How starting the MIDI went: each step's OSStatus (0: done).
public struct BridgeStartStatus: Equatable {
  public var client: Int32
  public var input: Int32
  public var output: Int32
  public init(client: Int32, input: Int32, output: Int32) {
    self.client = client; self.input = input; self.output = output
  }
  public var ok: Bool { client == 0 && input == 0 && output == 0 }
}

/// What the bridge hears from its MIDI layer.
public protocol BridgeMIDIEvents: AnyObject {
  func midiStarted(_ status: BridgeStartStatus)
  /// The endpoints changed (one came, one went): `sources` and `destinations` say what's there now.
  func midiChanged()
  /// MIDI 1.0 bytes from a source, in whatever pieces they came (a SysEx message may be split).
  func midiReceived(_ bytes: [UInt8], from source: EndpointID, at hostTime: UInt64)
}

/// The MIDI the bridge works over: CoreMIDI (`CoreMIDILayer`), or a fake in the tests.
public protocol BridgeMIDI: AnyObject {
  /// Makes the client and its ports, then tells `events` (`midiStarted`, at once or later).
  func start(_ events: BridgeMIDIEvents)
  func stop()
  var sources: [BridgeEndpoint] { get }
  var destinations: [BridgeEndpoint] { get }
  /// Listens to a source: OSStatus.
  func connect(_ source: EndpointID) -> Int32
  func disconnect(_ source: EndpointID)
  /// One whole MIDI 1.0 message to a destination (a SysEx message, F0 ... F7, or another with its
  /// status byte: no running status): OSStatus.
  func send(_ message: [UInt8], to destination: EndpointID) -> Int32
}

/// A whole SysEx message the bridge heard, and what it did with it.
public struct BridgeSysEx {
  public var bytes: [UInt8]
  public var source: BridgeEndpoint
  public var hostTime: UInt64
  /// Where it went (empty: nowhere: ours, None, a virtual source, or no one to send it to).
  public var sentTo: [BridgeEndpoint]
  /// The sends that failed: their OSStatus.
  public var failed: [(BridgeEndpoint, Int32)]
}

public final class SysExBridge: BridgeMIDIEvents {
  /// CONTROLLERS asked this many times in a row with no answer: the pedal's taken as not saying
  /// (it was reflashed to older firmware, say): no device marked as the rig's.
  public static let unansweredLimit = 3

  public let layer: BridgeMIDI
  private let lock = NSLock()

  // Under `lock`.
  private var _status: BridgeStartStatus?
  private var _sources: [EndpointID: BridgeEndpoint] = [:]
  private var _destinations: [BridgeEndpoint] = []
  private var _connected: [EndpointID: Int32] = [:]   // a source listened to, and how that went
  private var streams: [EndpointID: MIDIStream] = [:]
  private var running = false
  private var _rig: [RigController]?                  // the pedal's CONTROLLERS answer (nil: none)
  private var _unanswered = 0                         // CONTROLLERS asked since the last answer
  private var _chosen: [String: BridgeMode] = [:]     // each device's mode, by name: picked, or its first
  /// A device given its first mode (the rig known): to keep, as a pick is. Called under the bridge's
  /// lock: it mustn't call back into the bridge.
  public var onFirstMode: ((String, BridgeMode) -> Void)?
  private var _changes = 0
  // ...and what they make, worked out as they change (not for every message):
  private var _devices: [BridgeDevice] = []
  private var _modes: [EndpointID: BridgeMode] = [:]  // by device
  private var _gear: [BridgeEndpoint] = []            // other gear's destinations
  private var _pedalMain: [BridgeEndpoint] = []
  private var _pedalControllers: [BridgeEndpoint] = []
  private var _controllerSources = Set<EndpointID>()  // the pedal's sources of its controller traffic

  /// Counters, for the test screen's heartbeat.
  public struct Counts: Equatable {
    public var sysExIn = 0          // whole SysEx messages heard (any source)
    public var fromPedal = 0        // ...of them from the pedal
    public var forwarded = 0        // messages passed on, SysEx or not (one per destination)
    public var sent = 0             // ...and others sent (PITCH, CONTROLLERS, the test's)
    public var sendErrors = 0
    public var otherBytes = 0       // bytes of everything but SysEx (notes, CCs, clock) heard
    public init() {}
  }
  private var _counts = Counts()

  /// Every whole SysEx message heard, with what was done with it (on the MIDI thread).
  public var onSysEx: ((BridgeSysEx) -> Void)?
  /// Our own frames from the pedal (F0 7D ...: TUNER, INFO, CONTROLLERS), which go nowhere else (on the MIDI thread).
  public var onPedalFrame: (([UInt8], BridgeEndpoint) -> Void)?
  /// What the bridge has to say: endpoints come and gone, sources listened to, the rig's controllers, errors.
  public var onLog: ((String) -> Void)?

  public init(layer: BridgeMIDI) {
    self.layer = layer
  }

  private func locked<T>(_ f: () -> T) -> T {
    lock.lock(); defer { lock.unlock() }
    return f()
  }

  public var status: BridgeStartStatus? { locked { _status } }
  public var isRunning: Bool { locked { running } }
  public var counts: Counts { locked { _counts } }
  public var sources: [BridgeEndpoint] { locked { _sources.values.sorted { $0.name < $1.name } } }
  public var destinations: [BridgeEndpoint] { locked { _destinations } }
  /// How listening to each source went (OSStatus).
  public var connections: [EndpointID: Int32] { locked { _connected } }
  /// Every port of the pedal (USB, the Mate).
  public var pedalDestinations: [BridgeEndpoint] { locked { _destinations.filter { $0.hardware && $0.isPedal } } }
  /// Where PITCH and HELLO go: the pedal's main port (each pedal's: USB, the Mate).
  public var pedalMainDestinations: [BridgeEndpoint] { locked { _pedalMain } }
  /// Where other gear's messages and CONTROLLERS go: the pedal's Controllers port, or its one port.
  public var pedalControllerDestinations: [BridgeEndpoint] { locked { _pedalControllers } }
  public var otherDestinations: [BridgeEndpoint] { locked { _gear } }
  /// The other gear, a device each: the rig's first (as CONTROLLERS said), then by name.
  public var devices: [BridgeDevice] { locked { _devices } }
  /// The rig's controllers as the pedal last said them (nil: it hasn't, or doesn't).
  public var rig: [RigController]? { locked { _rig } }
  /// Counts up whenever the devices, the rig or a mode changes.
  public var changes: Int { locked { _changes } }

  /// Each device's mode, by name (BridgeHub keeps them). A device gets its first once the pedal has
  /// said which are the rig's (SysEx for the rig's, None for the rest: `RigMatch.defaultMode`), kept
  /// like a pick from then on (`onFirstMode`); till then it shows None and nothing's kept.
  public var chosen: [String: BridgeMode] {
    get { locked { _chosen } }
    set { locked { _chosen = newValue; recompute() } }
  }

  public func mode(of device: String) -> BridgeMode? { devices.first { $0.name == device }?.mode }

  public func start() {
    let go: Bool = locked {
      if running { return false }
      running = true
      return true
    }
    if go { layer.start(self) }
  }

  public func stop() {
    let was: Bool = locked {
      let was = running
      running = false
      _status = nil
      _sources = [:]
      _destinations = []
      _connected = [:]
      streams = [:]
      _rig = nil
      _unanswered = 0
      recompute()
      return was
    }
    if was { layer.stop() }
  }

  /// The devices, their modes and the pedal's ports, from the endpoints, the rig and the choices (under `lock`).
  private func recompute() {
    let pedal = _destinations.filter { $0.hardware && $0.isPedal }
    let withPort = Set(pedal.filter(\.isControllersPort).map(\.device))
    _pedalControllers = pedal.filter { $0.isControllersPort || !withPort.contains($0.device) }
    let main = pedal.filter { !$0.isControllersPort }
    let withMain = Set(main.map(\.device))
    _pedalMain = pedal.filter { !$0.isControllersPort || !withMain.contains($0.device) }
    let pedalSources = _sources.values.filter { $0.hardware && $0.isPedal }
    let sourceWithPort = Set(pedalSources.filter(\.isControllersPort).map(\.device))
    _controllerSources = Set(pedalSources.filter { $0.isControllersPort || !sourceWithPort.contains($0.device) }.map(\.id))
    _gear = _destinations.filter(\.isOtherGear)

    var ports: [EndpointID: [BridgeEndpoint]] = [:]
    var seen = Set<EndpointID>()
    for e in _sources.values.sorted(by: { $0.name < $1.name }) + _destinations where e.isGear && seen.insert(e.id).inserted {
      ports[e.device, default: []].append(e)
    }
    var devices: [BridgeDevice] = []
    for (id, ps) in ports where ps.contains(where: { !$0.isThru }) {
      let name = ps[0].deviceName
      let rc = _rig.flatMap { rig in ps.lazy.filter { !$0.isThru }.compactMap { RigMatch.controller(port: $0.name, in: rig) }.first }
      if _chosen[name] == nil, _rig != nil {          // (first seen with the rig known: its first mode, kept)
        let first = RigMatch.defaultMode(inRig: rc != nil)
        _chosen[name] = first
        onFirstMode?(name, first)
      }
      let picked = _chosen[name]
      devices.append(BridgeDevice(id: id, name: name, ports: ps, rigController: rc,
                                  mode: picked ?? .none, chosen: picked != nil))
    }
    devices.sort {
      $0.inRig != $1.inRig ? $0.inRig
        : $0.name.lowercased() != $1.name.lowercased() ? $0.name.lowercased() < $1.name.lowercased() : $0.id < $1.id
    }
    _devices = devices
    _modes = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0.mode) })
    _changes += 1
  }

  // MARK: the layer's events

  public func midiStarted(_ status: BridgeStartStatus) {
    locked { _status = status }
    if status.ok {
      log("MIDI client made")
    } else {
      log("MIDI client: client \(status.client), input port \(status.input), output port \(status.output) (OSStatus; 0 is fine)")
    }
    midiChanged()
  }

  public func midiChanged() {
    guard locked({ running }) else { return }
    let sources = layer.sources, destinations = layer.destinations
    var gone: [BridgeEndpoint] = [], came: [BridgeEndpoint] = []
    lock.lock()
    let now = Set(sources.map(\.id))
    for (id, e) in _sources where !now.contains(id) { gone.append(e) }
    for e in sources where _sources[e.id] == nil { came.append(e) }
    for e in gone {
      _sources[e.id] = nil
      _connected[e.id] = nil
      streams[e.id] = nil                          // (a message it was in the middle of: dropped)
    }
    for e in sources { _sources[e.id] = e }
    let oldDest = Set(_destinations.map(\.id))
    let newDest = destinations.filter { !oldDest.contains($0.id) }
    let goneDest = _destinations.filter { d in !destinations.contains { $0.id == d.id } }
    _destinations = destinations
    let noPedal = !destinations.contains { $0.hardware && $0.isPedal }
    let forgot = noPedal && _rig != nil
    if noPedal { _rig = nil; _unanswered = 0 }
    recompute()
    lock.unlock()
    for e in gone {
      layer.disconnect(e.id)
      log("source gone: \(e.name)")
    }
    for e in came {
      let err = layer.connect(e.id)
      locked { _connected[e.id] = err }
      log("source: \(describe(e))" + (err == 0 ? ", listening" : ", not listening: OSStatus \(err)"))
    }
    for e in goneDest { log("destination gone: \(e.name)") }
    for e in newDest { log("destination: \(describe(e))") }
    if forgot { log("the pedal's gone: no device marked as the rig's") }
    if !(gone.isEmpty && came.isEmpty && goneDest.isEmpty && newDest.isEmpty) { askControllers() }
  }

  private func describe(_ e: BridgeEndpoint) -> String {
    e.name + (!e.hardware ? " (not hardware: not bridged)"
              : e.isControllersPort ? " (the pedal's Controllers port)"
              : e.isPedal ? " (the pedal)"
              : e.isThru ? " (a thru port: not bridged)" : "")
  }

  public func midiReceived(_ bytes: [UInt8], from source: EndpointID, at hostTime: UInt64) {
    var whole: [[UInt8]] = []
    lock.lock()
    guard running, let src = _sources[source] else { lock.unlock(); return }
    var s = streams[source] ?? MIDIStream()
    let before = s.otherBytes
    s.feed(bytes) { whole.append($0) }
    _counts.otherBytes += s.otherBytes - before
    streams[source] = s
    let sysExCount = whole.reduce(0) { $0 + ($1[0] == 0xF0 ? 1 : 0) }
    _counts.sysExIn += sysExCount
    if src.isPedal { _counts.fromPedal += sysExCount }
    let fromPedal = src.hardware && src.isPedal
    let gear = fromPedal && _controllerSources.contains(src.id) ? _gear : []
    let modes = _modes
    let srcMode = src.isOtherGear ? modes[src.device] ?? BridgeMode.none : BridgeMode.none
    let pedal = _pedalControllers
    lock.unlock()

    for m in whole {
      let sysEx = m[0] == 0xF0
      let ours = sysEx && m.count > 1 && m[1] == PedalSysEx.id[0]
      var to: [BridgeEndpoint] = []
      if fromPedal {
        if !ours {
          to = gear.filter { d in
            let mode = modes[d.device] ?? BridgeMode.none
            return sysEx ? mode != .none : mode == .all && !d.isSidePort
          }
        }
      } else if src.isOtherGear && (sysEx ? srcMode != .none : srcMode == .all && !src.isSidePort) {
        to = pedal
      }
      var failed: [(BridgeEndpoint, Int32)] = []
      for d in to {
        let err = layer.send(m, to: d.id)
        if err != 0 { failed.append((d, err)) }
      }
      if !to.isEmpty {
        locked {
          _counts.forwarded += to.count - failed.count
          _counts.sendErrors += failed.count
        }
      }
      if fromPedal && ours { pedalFrame(m, src) }
      if sysEx {
        onSysEx?(BridgeSysEx(bytes: m, source: src, hostTime: hostTime, sentTo: to.filter { d in !failed.contains { $0.0 == d } },
                             failed: failed))
      }
    }
  }

  /// One of our frames from the pedal: a CONTROLLERS answer read, then handed on.
  private func pedalFrame(_ m: [UInt8], _ src: BridgeEndpoint) {
    if let f = PedalSysEx.parse(m), f.cmd == PedalSysEx.cmdControllersAnswer, let rig = PedalSysEx.parseControllers(f.body) {
      let changed: Bool = locked {
        _unanswered = 0
        guard rig != _rig else { return false }
        _rig = rig
        recompute()
        return true
      }
      if changed {
        log("the rig's controllers: " + (rig.isEmpty ? "none" : rig.map { "\($0.name) (\(Self.dialectName($0.dialect)))" }.joined(separator: ", ")))
      }
    }
    onPedalFrame?(m, src)
  }

  static func dialectName(_ d: UInt8) -> String {
    d == RigController.akai ? "Akai" : d == RigController.miniLab3 ? "MiniLab 3" : "dialect \(d)"
  }

  // MARK: sending

  /// Asks the pedal which controllers its rig plays (CONTROLLERS, on its Controllers port, else its
  /// one port): when it's found, when the ports change, and every so often (BridgeHub). After
  /// `unansweredLimit` asks with no answer, nothing's marked. How many ports it went to.
  @discardableResult
  public func askControllers() -> Int {
    let (to, forgot): ([BridgeEndpoint], Bool) = locked {
      guard running, !_pedalControllers.isEmpty else { return ([], false) }
      var forgot = false
      if _unanswered >= Self.unansweredLimit && _rig != nil {
        _rig = nil
        recompute()
        forgot = true
      }
      _unanswered += 1
      return (_pedalControllers, forgot)
    }
    if forgot { log("the pedal doesn't answer CONTROLLERS: no device marked as the rig's") }
    var ok = 0
    for d in to where send(PedalSysEx.controllersQuery(), to: d) == 0 { ok += 1 }
    return ok
  }

  /// A whole SysEx message to the pedal's main port (each pedal's: USB, the Mate): how many took it.
  @discardableResult
  public func sendToPedal(_ m: [UInt8]) -> Int {
    var ok = 0
    for d in pedalMainDestinations where send(m, to: d) == 0 { ok += 1 }
    return ok
  }

  /// A whole message to one destination: OSStatus.
  @discardableResult
  public func send(_ m: [UInt8], to d: BridgeEndpoint) -> Int32 {
    let err = layer.send(m, to: d.id)
    locked {
      if err == 0 { _counts.sent += 1 } else { _counts.sendErrors += 1 }
    }
    return err
  }

  private func log(_ s: String) { onLog?(s) }
}
