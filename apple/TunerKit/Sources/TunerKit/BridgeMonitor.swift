// The bridge's test screen, its model (apple/README.md, "The bridge test"): a
// timestamped log of what the bridge sees and does, a heartbeat line every few
// seconds (so after the host's been in the background, the log says whether MIDI
// went on flowing), and the test itself: a Device Inquiry to every hardware
// destination, the pedal asked who it is (HELLO on its main port, answered INFO: SYSEX.md), and the
// answers listed with when and where they came from.

import Foundation

extension PedalSysEx {
  public static let cmdHello: UInt8 = 0x01
  public static let cmdInfo: UInt8 = 0x41

  /// The MIDI Device Inquiry (Universal Non-Real Time, every device: F0 7E 7F 06 01 F7).
  public static let deviceInquiry: [UInt8] = [0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7]

  /// One of our frames: F0 7D 49 43 <cmd> <seq> <body> <check> F7.
  public static func frame(cmd: UInt8, seq: UInt8, body: [UInt8] = []) -> [UInt8] {
    let covered = [cmd & 0x7F, seq & 0x7F] + body.map { $0 & 0x7F }
    var crc = covered.withUnsafeBufferPointer { crc32($0) }
    var f: [UInt8] = [0xF0] + id + covered
    for _ in 0..<checkLen { f.append(UInt8(crc & 0x7F)); crc >>= 7 }
    f.append(0xF7)
    return f
  }

  /// Whether a whole message is one of our frames, its check right: its cmd, seq and body.
  public static func parse(_ m: [UInt8]) -> (cmd: UInt8, seq: UInt8, body: [UInt8])? {
    guard m.count >= 7 + checkLen, m[0] == 0xF0, m[m.count - 1] == 0xF7,
          m[1] == id[0], m[2] == id[1], m[3] == id[2] else { return nil }
    let at = m.count - 1 - checkLen
    var check: UInt32 = 0
    for k in 0..<checkLen { check |= UInt32(m[at + k] & 0x7F) << (7 * UInt32(k)) }
    guard check == m.withUnsafeBufferPointer({ crc32(UnsafeBufferPointer(rebasing: $0[4..<at])) }) else { return nil }
    return (m[4], m[5], Array(m[6..<at]))
  }

  /// What INFO says, in words: the protocol, the firmware's version, name and build, the rig.
  public static func describeInfo(_ body: [UInt8]) -> String {
    guard let proto = body.first else { return "INFO (empty)" }
    func num(_ at: Int, _ n: Int) -> UInt32? {
      guard at + n <= body.count else { return nil }
      var v: UInt32 = 0
      for k in 0..<n { v |= UInt32(body[at + k] & 0x7F) << (7 * UInt32(k)) }
      return v
    }
    var s = "protocol \(proto)"
    if body.count >= 38 { s += ", firmware \(body[35]).\(body[36]).\(body[37])" }
    if let b = num(51, 5) { s += ", build \(String(b, radix: 16))" }
    let rigAt = proto >= 15 ? 84 : proto >= 7 ? 58 : 57
    if rigAt < body.count {
      let n = Int(body[rigAt])
      if rigAt + 1 + n <= body.count {
        let rig = String(decoding: body[(rigAt + 1)..<(rigAt + 1 + n)], as: UTF8.self)
        let name = String(decoding: body[(rigAt + 1 + n)...], as: UTF8.self)
        s = "\"\(name)\", " + s + (rig.isEmpty ? "" : ", rig \"\(rig)\"")
      }
    }
    return s
  }

  /// An Identity Reply (F0 7E <device> 06 02 <manufacturer> <family> <model> <version> F7), in words; nil if it isn't one.
  public static func describeIdentity(_ m: [UInt8]) -> String? {
    guard m.count >= 6, m[0] == 0xF0, m[1] == 0x7E, m[3] == 0x06, m[4] == 0x02, m.last == 0xF7 else { return nil }
    let mfr = m[5] == 0 && m.count > 8 ? Array(m[5...7]) : [m[5]]
    let rest = m.count - 1 > 5 + mfr.count ? Array(m[(5 + mfr.count)..<(m.count - 1)]) : []
    let known: [[UInt8]: String] = [[0x47]: "Akai", [0x00, 0x20, 0x6B]: "Arturia", [0x42]: "Korg",
                                    [0x41]: "Roland", [0x43]: "Yamaha", [0x00, 0x20, 0x29]: "Novation",
                                    [0x00, 0x01, 0x74]: "Fractal", [0x7D]: "non-commercial"]
    let who = known[mfr].map { "\($0) (\(hex(mfr)))" } ?? hex(mfr)
    return "Identity Reply: \(who), family/model/version \(hex(rest))"
  }

  public static func hex<C: Collection>(_ b: C, max: Int = 1000) -> String where C.Element == UInt8 {
    let shown = b.prefix(max).map { String(format: "%02X", $0) }.joined(separator: " ")
    return b.count > max ? shown + " … (\(b.count) bytes)" : shown
  }
}

public final class BridgeMonitor {
  public static let heartbeatSeconds = 5.0
  public static let maxLines = 4000

  public struct Reply: Equatable {
    public var time: Date
    public var port: String
    public var text: String
  }

  public let bridge: SysExBridge
  private let lock = NSLock()
  private var _lines: [String] = []
  private var _replies: [Reply] = []
  private var _changes = 0
  private var _testing = false
  private var last = SysExBridge.Counts()
  private var lastCycles = 0
  private var timer: DispatchSourceTimer?
  private let helloSeq: UInt8 = 0x33

  /// Audio render cycles so far (the plugin's, summed): the heartbeat says how many since the last.
  public var audioCycles: () -> Int = { 0 }
  /// The host in front or in the background, as the heartbeat says it.
  public var hostState: () -> String = { "" }
  /// Called (on any thread) when something new is logged.
  public var onChange: (() -> Void)?

  private static let clock: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "HH:mm:ss.SSS"
    return f
  }()

  public init(bridge: SysExBridge) {
    self.bridge = bridge
  }

  deinit { timer?.cancel() }

  public var lines: [String] { lock.lock(); defer { lock.unlock() }; return _lines }
  public var replies: [Reply] { lock.lock(); defer { lock.unlock() }; return _replies }
  /// Counts up with each change: the screen redraws when it moves.
  public var changes: Int { lock.lock(); defer { lock.unlock() }; return _changes }
  public var testing: Bool { lock.lock(); defer { lock.unlock() }; return _testing }

  public func log(_ s: String, at time: Date = Date()) {
    lock.lock()
    _lines.append(Self.clock.string(from: time) + "  " + s)
    if _lines.count > Self.maxLines { _lines.removeFirst(_lines.count - Self.maxLines) }
    _changes += 1
    lock.unlock()
    onChange?()
  }

  public func clear() {
    lock.lock()
    _lines = []
    _replies = []
    _changes += 1
    lock.unlock()
    onChange?()
  }

  /// A whole SysEx message the bridge heard (`SysExBridge.onSysEx`).
  public func heard(_ e: BridgeSysEx, at time: Date = Date()) {
    let from = e.source.name
    if let f = PedalSysEx.parse(e.bytes) {
      switch f.cmd {
      case PedalSysEx.cmdInfo:
        let text = "INFO: " + PedalSysEx.describeInfo(f.body)
        addReply(Reply(time: time, port: from, text: text))
        log("from \(from): \(text)", at: time)
      case PedalSysEx.cmdTuner:
        log("from \(from): TUNER " + (f.body.first == 1 ? "opened" : "closed"), at: time)
      default:
        break                                       // (the editor's traffic, PITCH: counted, not logged)
      }
      return
    }
    if e.bytes.count > 1 && e.bytes[1] == PedalSysEx.id[0] { return }     // (ours, garbled or not a frame)
    var line = "from \(from): " + (e.bytes == PedalSysEx.deviceInquiry ? "Device Inquiry"
                                    : PedalSysEx.hex(e.bytes, max: 24))
    if let id = PedalSysEx.describeIdentity(e.bytes) {
      addReply(Reply(time: time, port: from, text: id))
      line += " (\(id))"
    }
    if !e.sentTo.isEmpty { line += " → " + e.sentTo.map(\.name).joined(separator: ", ") }
    else if !e.source.hardware { line += " (not hardware: not passed on)" }
    else if e.source.isPedal {
      let controllers = bridge.pedalControllerDestinations.contains { $0.device == e.source.device && $0.isControllersPort }
      line += controllers && !e.source.isControllersPort ? " (the main port's: not passed on)" : " (no gear at SysEx or All: not passed on)"
    } else {
      line += bridge.mode(of: e.source.deviceName) == BridgeMode.none ? " (None: not passed on)" : " (no pedal: not passed on)"
    }
    for (d, err) in e.failed { line += "; to \(d.name) failed: OSStatus \(err)" }
    log(line, at: time)
  }

  private func addReply(_ r: Reply) {
    lock.lock(); _replies.append(r); _changes += 1; lock.unlock()
  }

  /// The test: what the client is, every source and destination, a Device Inquiry to
  /// every hardware destination, HELLO to the pedal; then a heartbeat every few seconds.
  public func runTest() {
    lock.lock(); _testing = true; lock.unlock()
    log("— test —")
    if let s = bridge.status {
      log(s.ok ? "MIDI client: made (OSStatus 0)"
               : "MIDI client: client \(s.client), input port \(s.input), output port \(s.output) (OSStatus; 0 is fine)")
    } else {
      log("MIDI client: not made yet")
    }
    let conns = bridge.connections
    let sources = bridge.sources, dests = bridge.destinations
    log("sources (\(sources.count)):" + (sources.isEmpty ? " none" : ""))
    for e in sources {
      let c = conns[e.id].map { $0 == 0 ? "listening" : "not listening (OSStatus \($0))" } ?? "not listening"
      log("  \(e.name)\(role(e)), \(c)")
    }
    log("destinations (\(dests.count)):" + (dests.isEmpty ? " none" : ""))
    for e in dests { log("  \(e.name)\(role(e))") }
    for d in dests where d.hardware {
      if d.isThru { log("no Device Inquiry to \(d.name): a thru port (on to the gear on its MIDI out)"); continue }
      let err = bridge.send(PedalSysEx.deviceInquiry, to: d)
      log("Device Inquiry to \(d.name): " + (err == 0 ? "sent" : "failed, OSStatus \(err)"))
    }
    let pedals = bridge.pedalMainDestinations
    if pedals.isEmpty { log("no pedal among the destinations: no INFO asked") }
    for d in pedals {
      let err = bridge.send(PedalSysEx.frame(cmd: PedalSysEx.cmdHello, seq: helloSeq), to: d)
      log("HELLO (who are you?) to \(d.name): " + (err == 0 ? "sent" : "failed, OSStatus \(err)"))
    }
    startHeartbeat()
  }

  private func role(_ e: BridgeEndpoint) -> String {
    !e.hardware ? " (not hardware: not bridged)" : e.isControllersPort ? " (the pedal's Controllers port)"
      : e.isPedal ? " (the pedal)" : e.isThru ? " (a thru port: not bridged)" : ""
  }

  /// Arturia's screen text (two lines), as the pedal sends a MiniLab 3 (F0 00 20 6B 7F 42 04 02 60
  /// 01 <line 1> 00 02 <line 2> 00 F7: tools/minilab_probe.swift's form).
  public static func arturiaText(_ line1: String, _ line2: String) -> [UInt8] {
    func ascii(_ s: String) -> [UInt8] { Array(s.utf8.filter { $0 >= 0x20 && $0 < 0x7F }.prefix(30)) }
    return [0xF0, 0x00, 0x20, 0x6B, 0x7F, 0x42, 0x04, 0x02, 0x60, 0x01] + ascii(line1) + [0x00, 0x02] + ascii(line2) + [0x00, 0xF7]
  }

  /// The sending half alone: text on every MiniLab's screen ("iCap'n bridge" / the time), whether
  /// or not anything comes back.
  public func sayHello(at time: Date = Date()) {
    let minilabs = bridge.otherDestinations.filter { $0.name.lowercased().contains("minilab") }
    if minilabs.isEmpty { log("no MiniLab among the destinations: no text sent") }
    let clock = DateFormatter()
    clock.dateFormat = "HH:mm:ss"
    for d in minilabs {
      let err = bridge.send(Self.arturiaText("iCap'n bridge", clock.string(from: time)), to: d)
      log("screen text to \(d.name): " + (err == 0 ? "sent (its screen should say \"iCap'n bridge\")" : "failed, OSStatus \(err)"))
    }
  }

  public func startHeartbeat() {
    lock.lock()
    let start = timer == nil
    lock.unlock()
    guard start else { return }
    last = bridge.counts
    lastCycles = audioCycles()
    let t = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    t.schedule(deadline: .now() + Self.heartbeatSeconds, repeating: Self.heartbeatSeconds, leeway: .milliseconds(200))
    t.setEventHandler { [weak self] in self?.beat() }
    lock.lock(); timer = t; lock.unlock()
    t.resume()
  }

  /// One heartbeat line: what's happened since the last.
  public func beat(at time: Date = Date()) {
    let c = bridge.counts, cycles = audioCycles()
    let line = "♥ since the last: SysEx in \(c.sysExIn - last.sysExIn) (from the pedal \(c.fromPedal - last.fromPedal)), "
      + "passed on \(c.forwarded - last.forwarded), sent \(c.sent - last.sent), errors \(c.sendErrors - last.sendErrors), "
      + "other MIDI in \(c.otherBytes - last.otherBytes) bytes, audio \(cycles - lastCycles) cycles"
      + { let h = hostState(); return h.isEmpty ? "" : ", host \(h)" }()
    last = c
    lastCycles = cycles
    log(line, at: time)
  }

  /// The whole log, for Copy log: a header (when, the client, the ports, the answers), then every line.
  public func text() -> String {
    var s = "iCap'n bridge test, copied \(ISO8601DateFormatter().string(from: Date()))\n"
    let devices: [String] = bridge.devices.map { d in
      var t = "\(d.name) \(d.mode.title)"
      if !d.chosen { t += " (not set yet: the pedal hasn't said which are the rig's)" }
      if let c = d.rigController { t += " (in the rig: \(c.name))" }
      return t
    }
    s += "devices: " + devices.joined(separator: "; ")
    var rig = "not said"
    if let r = bridge.rig { rig = r.isEmpty ? "none" : r.map(\.name).joined(separator: ", ") }
    s += "\nthe rig's controllers: " + rig
    if let st = bridge.status { s += "\nclient OSStatus \(st.client), input \(st.input), output \(st.output)" }
    s += "\nsources: " + bridge.sources.map { $0.name + role($0) }.joined(separator: "; ")
    s += "\ndestinations: " + bridge.destinations.map { $0.name + role($0) }.joined(separator: "; ")
    s += "\nanswers:\n"
    for r in replies { s += "  \(Self.clock.string(from: r.time))  \(r.port): \(r.text)\n" }
    s += "log:\n" + lines.joined(separator: "\n") + "\n"
    return s
  }
}
