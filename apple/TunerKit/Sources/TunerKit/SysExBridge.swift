// The SysEx bridge (TUNER.md, "The bridge"; apple/README.md): what the plugin
// passes between the pedal and the other gear on the same iPhone or iPad, with
// a CoreMIDI client of its own, for hosts that drop SysEx (Cubasis). Only SysEx:
//
// - from the pedal (its USB port, "iCap'n MIDI Controller", or the radio's Mate),
//   every SysEx message that isn't ours (F0 7D: our frames, SYSEX.md) goes to every
//   other hardware destination: the pedal's Device Inquiry, a controller's screen
//   text, popups and pad colors (Arturia's F0 00 20 6B, Akai's F0 47);
// - from any other hardware source, every SysEx message goes to the pedal (the
//   Identity Replies to its Device Inquiry, among them);
// - notes, CCs and everything else: never. The host carries those; doubling
//   them would play every note twice.
//
// A host that passes SysEx itself (AUM, if routed so) gets each message there twice:
// harmless (a Device Inquiry answered twice, the same screen text drawn twice).
// Other apps' virtual ports, the network session and the IAC bus are never
// sources or destinations of the bridge: only hardware (a CoreMIDI device's
// entity). Nor a controller's thru port ("Minilab3 DIN THRU": its MIDI out jack,
// on to whatever's plugged in there, not the controller). The MIDI itself is behind `BridgeMIDI` (CoreMIDILayer.swift for
// CoreMIDI), so the rules are tested with a fake one.

import Foundation

public typealias EndpointID = Int32     // CoreMIDI's unique ID: an endpoint's, kept across a replug

/// A source or a destination.
public struct BridgeEndpoint: Equatable, Hashable {
  public var id: EndpointID
  public var name: String
  /// Part of a device (USB, Bluetooth): not another app's virtual port, the network session or the IAC bus.
  public var hardware: Bool

  public init(id: EndpointID, name: String, hardware: Bool) {
    self.id = id; self.name = name; self.hardware = hardware
  }

  /// The pedal: its USB port's name ("iCap'n MIDI Controller", csource/usb_descriptors.c,
  /// as the editor's `pedal.js` finds it), or the radio's Mate ("Midi Mate").
  public var isPedal: Bool { BridgeEndpoint.isPedalName(name) }

  /// A thru port ("Minilab3 DIN THRU"): what's sent there goes out the device's MIDI jack, to other gear.
  public var isThru: Bool { name.lowercased().contains("thru") }

  /// What the bridge sends other gear's SysEx to: hardware, not the pedal, not a thru port.
  public var isOtherGear: Bool { hardware && !isPedal && !isThru }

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
  /// One whole SysEx message (F0 ... F7) to a destination: OSStatus.
  func send(_ message: [UInt8], to destination: EndpointID) -> Int32
}

/// A whole SysEx message the bridge heard, and what it did with it.
public struct BridgeSysEx {
  public var bytes: [UInt8]
  public var source: BridgeEndpoint
  public var hostTime: UInt64
  /// Where it went (empty: nowhere: ours, the bridge off, a virtual source, or no one to send it to).
  public var sentTo: [BridgeEndpoint]
  /// The sends that failed: their OSStatus.
  public var failed: [(BridgeEndpoint, Int32)]
}

public final class SysExBridge: BridgeMIDIEvents {
  public let layer: BridgeMIDI
  private let lock = NSLock()

  // Under `lock`.
  private var _forwarding = true
  private var _status: BridgeStartStatus?
  private var _sources: [EndpointID: BridgeEndpoint] = [:]
  private var _destinations: [BridgeEndpoint] = []
  private var _connected: [EndpointID: Int32] = [:]   // a source listened to, and how that went
  private var streams: [EndpointID: SysExStream] = [:]
  private var running = false

  /// Counters, for the test screen's heartbeat.
  public struct Counts: Equatable {
    public var sysExIn = 0          // whole SysEx messages heard (any source)
    public var fromPedal = 0        // ...of them from the pedal
    public var forwarded = 0        // messages sent on (one per destination)
    public var sent = 0             // ...and others sent (PITCH, the test's)
    public var sendErrors = 0
    public var otherBytes = 0       // bytes of everything but SysEx (notes, CCs, clock), never forwarded
    public init() {}
  }
  private var _counts = Counts()

  /// Every whole SysEx message heard, with what was done with it (on the MIDI thread).
  public var onSysEx: ((BridgeSysEx) -> Void)?
  /// Our own frames from the pedal (F0 7D ...: TUNER, INFO), which go nowhere else (on the MIDI thread).
  public var onPedalFrame: (([UInt8], BridgeEndpoint) -> Void)?
  /// What the bridge has to say: endpoints come and gone, sources listened to, errors.
  public var onLog: ((String) -> Void)?

  public init(layer: BridgeMIDI) {
    self.layer = layer
  }

  private func locked<T>(_ f: () -> T) -> T {
    lock.lock(); defer { lock.unlock() }
    return f()
  }

  /// Whether SysEx is passed on (and PITCH and TUNER go directly). Off, the bridge only listens.
  public var forwarding: Bool {
    get { locked { _forwarding } }
    set { locked { _forwarding = newValue } }
  }
  public var status: BridgeStartStatus? { locked { _status } }
  public var isRunning: Bool { locked { running } }
  public var counts: Counts { locked { _counts } }
  public var sources: [BridgeEndpoint] { locked { _sources.values.sorted { $0.name < $1.name } } }
  public var destinations: [BridgeEndpoint] { locked { _destinations } }
  /// How listening to each source went (OSStatus).
  public var connections: [EndpointID: Int32] { locked { _connected } }
  public var pedalDestinations: [BridgeEndpoint] { locked { _destinations.filter { $0.hardware && $0.isPedal } } }
  public var otherDestinations: [BridgeEndpoint] { locked { _destinations.filter(\.isOtherGear) } }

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
      return was
    }
    if was { layer.stop() }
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
  }

  private func describe(_ e: BridgeEndpoint) -> String {
    e.name + (!e.hardware ? " (not hardware: not bridged)" : e.isPedal ? " (the pedal)" : e.isThru ? " (a thru port: not bridged)" : "")
  }

  public func midiReceived(_ bytes: [UInt8], from source: EndpointID, at hostTime: UInt64) {
    var whole: [[UInt8]] = []
    lock.lock()
    guard running, let src = _sources[source] else { lock.unlock(); return }
    var s = streams[source] ?? SysExStream()
    let before = s.otherBytes
    s.feed(bytes) { whole.append($0) }
    _counts.otherBytes += s.otherBytes - before
    streams[source] = s
    let forwarding = _forwarding
    let pedals = _destinations.filter { $0.hardware && $0.isPedal }
    let others = _destinations.filter(\.isOtherGear)
    _counts.sysExIn += whole.count
    if src.isPedal { _counts.fromPedal += whole.count }
    lock.unlock()

    for m in whole {
      let ours = m.count > 1 && m[1] == PedalSysEx.id[0]
      var to: [BridgeEndpoint] = []
      if forwarding && src.hardware {
        if src.isPedal { if !ours { to = others } }
        else { to = pedals }
      }
      var failed: [(BridgeEndpoint, Int32)] = []
      for d in to {
        let err = layer.send(m, to: d.id)
        if err != 0 { failed.append((d, err)) }
      }
      locked {
        _counts.forwarded += to.count - failed.count
        _counts.sendErrors += failed.count
      }
      if src.isPedal && ours && src.hardware { onPedalFrame?(m, src) }
      onSysEx?(BridgeSysEx(bytes: m, source: src, hostTime: hostTime, sentTo: to.filter { d in !failed.contains { $0.0 == d } },
                           failed: failed))
    }
  }

  // MARK: sending

  /// A whole SysEx message to the pedal (every port of it: USB, the Mate): how many took it.
  @discardableResult
  public func sendToPedal(_ m: [UInt8]) -> Int {
    var ok = 0
    for d in pedalDestinations where send(m, to: d) == 0 { ok += 1 }
    return ok
  }

  /// A whole SysEx message to one destination: OSStatus.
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
