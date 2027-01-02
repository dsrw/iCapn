// The firmware running in the plugin (apple/PLUGIN.md): the engine the browser's simulator runs
// (sim/host/api.nim over the host HAL), native. It's the pedal without a pedal: a rig runs here,
// MIDI from the host's tracks goes in and its MIDI goes back out, and the editor in the plugin's
// window talks to it over SysEx as it would to a pedal (HELLO, uploads, the mirror's stream).
//
// The firmware's state is global, so there's one engine a process (`shared`): every instance of
// the plugin in one host session shares it. It runs on a queue of its own, never the audio
// thread: the host's MIDI comes in through `fromHost` (the audio thread writes it, never waiting),
// the editor's through `midiIn`; what it sends is split between the host (`toHost`, which the
// audio thread drains: everything but our own SysEx) and the editors in the plugins' windows (our
// SysEx, F0 7D: `listen`). The firmware's second USB port, "iCap'n Controllers" (the controllers
// the rig plays: CONTROLLERS.md, "Where it goes"), is the plugin's second MIDI output: what goes
// out there, all of it (a CONTROLLERS answer too), into `toControllers`; what the host sends the
// plugin on that cable into `fromControllers`.

import CIcapEngine
import Foundation

public final class IcapEngine {
  public static let shared = IcapEngine()

  /// What it sends that goes to the host (one message each), on the engine's queue (tests;
  /// the plugin reads `toHost`).
  public var onMIDI: (([UInt8]) -> Void)?
  private var listeners: [Int: ([UInt8]) -> Void] = [:]
  private var nextListener = 0

  /// The host's MIDI in (the audio thread writes it: `tryWrite`), and what goes back to the host
  /// (the audio thread drains it). Both whole messages.
  public let fromHost = ByteRing()
  public let toHost = ByteRing()
  /// ...and the Controllers port's, the same way.
  public let fromControllers = ByteRing()
  public let toControllers = ByteRing()
  /// What it sends the controllers (one message each), on the engine's queue (tests).
  public var onControllerMIDI: (([UInt8]) -> Void)?

  public private(set) var booted = false
  public private(set) var boardName = ""
  public private(set) var switches = 0

  /// The pace the clock is kept at while running: the firmware's own (a pass each 4 ms).
  public static let tickMs = 4.0

  let queue = DispatchQueue(label: "com.icapn.engine", qos: .userInitiated)
  private var timer: DispatchSourceTimer?
  private var last = DispatchTime.now()
  private let inLock = NSLock()
  private var inbox: [UInt8] = []
  private var parser = MIDIStream()
  private var ctlParser = MIDIStream()

  public init() {}

  // MARK: booting

  /// Boot on `board` (a shipped board's key, "" the STD10, or a board described as JSON:
  /// `board_io.board_from_description`) with a stored rig (`program`, `config`: what an upload
  /// leaves, as `store()` gives it), or the first-run rig. `id`: its unique ID (INFO's: 8 bytes,
  /// 7-bit), which an editor knows it by. Synchronous; call `start` to run it.
  public func boot(board: String, program: Data? = nil, config: Data? = nil, id: [UInt8] = []) {
    queue.sync {
      icap_init()
      if !id.isEmpty { put(Data(id.prefix(8))); icap_set_unique_id() }
      if let program, !program.isEmpty { put(program); icap_store_set(0, Int32(program.count)) }
      if let config, !config.isEmpty { put(config); icap_store_set(1, Int32(config.count)) }
      let name = Array(board.utf8)
      put(Data(name))
      switches = Int(icap_boot(Int32(name.count)))
      boardName = string(icap_board_name_ptr(), icap_board_name_len())
      booted = true
      last = .now()
    }
  }

  /// Run it on real time: the clock advanced every `tickMs`, its input taken and its output
  /// handed on as it goes.
  public func start() {
    queue.sync {
      guard timer == nil else { return }
      let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
      t.schedule(deadline: .now(), repeating: .microseconds(Int(Self.tickMs * 1000)), leeway: .microseconds(500))
      t.setEventHandler { [weak self] in self?.tick() }
      last = .now()
      timer = t
      t.resume()
    }
  }

  public func stop() {
    queue.sync {
      timer?.cancel()
      timer = nil
    }
  }

  private func tick() {
    let now = DispatchTime.now()
    let ms = Double(now.uptimeNanoseconds &- last.uptimeNanoseconds) / 1e6
    last = now
    step(ms: min(ms, 100))      // (a stall isn't caught up in one go)
  }

  /// Advance its clock by `ms` (tests, and the timer): input first, then every pass due, then
  /// its output handed on. On the engine's queue.
  func step(ms: Double) {
    guard booted else { return }
    inLock.lock()
    var input = inbox
    inbox.removeAll(keepingCapacity: true)
    inLock.unlock()
    for m in fromHost.readAll() { input.append(contentsOf: m) }
    if !input.isEmpty {
      put(Data(input))
      icap_midi_in(Int32(input.count))
    }
    var ctl: [UInt8] = []
    for m in fromControllers.readAll() { ctl.append(contentsOf: m) }
    if !ctl.isEmpty {
      put(Data(ctl))
      icap_ctl_in(Int32(ctl.count))
    }
    icap_run(ms)
    let c = Int(icap_ctl_out_len())
    if c > 0, let p = icap_ctl_out_ptr() {
      let bytes = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: c))
      icap_ctl_out_clear()
      for m in ctlParser.take(bytes) {
        toControllers.write(m)
        onControllerMIDI?(m)
      }
    }
    let n = Int(icap_midi_out_len())
    if n > 0, let p = icap_midi_out_ptr() {
      let bytes = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: n))
      icap_midi_out_clear()
      for m in parser.take(bytes) {
        if m.count > 1, m[0] == 0xF0, m[1] == 0x7D {        // ours: the editors'
          for l in listeners.values { l(m) }
          continue
        }
        toHost.write(m)
        onMIDI?(m)
      }
    }
  }

  /// Run for `ms` of its clock right now (tests): no timer, no waiting.
  public func run(ms: Double) {
    queue.sync {
      var left = ms
      while left > 0 {
        let d = min(left, Self.tickMs)
        step(ms: d)
        left -= d
      }
    }
  }

  // MARK: the editors

  /// Hear its own SysEx (F0 7D), on the engine's queue: an editor in a plugin's window, which
  /// talks to it as to a pedal (`midiIn`). Every listener hears every frame, as two editors on
  /// one pedal's port would. Returns what `unlisten` takes.
  public func listen(_ fn: @escaping ([UInt8]) -> Void) -> Int {
    queue.sync {
      nextListener += 1
      listeners[nextListener] = fn
      return nextListener
    }
  }

  public func unlisten(_ token: Int) {
    queue.sync { _ = listeners.removeValue(forKey: token) }
  }

  // MARK: input

  /// MIDI in from an editor (or a test): whole messages, from any thread but the audio thread
  /// (which writes `fromHost`).
  public func midiIn(_ bytes: [UInt8]) {
    inLock.lock()
    inbox.append(contentsOf: bytes)
    inLock.unlock()
  }

  /// A footswitch of its board (tests; the editor presses them over SysEx as on a pedal).
  public func setSwitch(_ i: Int, down: Bool) {
    queue.sync { icap_switch(Int32(i), down ? 1 : 0) }
  }

  // MARK: state

  /// What it keeps (an upload's program and config), for the host's project.
  public func store() -> (program: Data, config: Data) {
    queue.sync { (copy(0), copy(1)) }
  }

  /// Why it stopped, if it did ("" running).
  public var fault: String {
    queue.sync { string(icap_fault_ptr(), icap_fault_len()) }
  }

  // MARK: helpers (on the queue)

  private func put(_ data: Data) {
    guard !data.isEmpty, let p = icap_buf(Int32(data.count)) else { return }
    data.copyBytes(to: p.assumingMemoryBound(to: UInt8.self), count: data.count)
  }

  private func copy(_ kind: Int32) -> Data {
    let n = Int(icap_store_len(kind))
    guard n > 0, let p = icap_store_ptr(kind) else { return Data() }
    return Data(bytes: p, count: n)
  }

  private func string(_ p: UnsafeMutableRawPointer?, _ n: Int32) -> String {
    guard let p, n > 0 else { return "" }
    return String(decoding: UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: Int(n)), as: UTF8.self)
  }
}

/// A MIDI byte stream cut into whole messages (SysEx F0..F7 kept whole across calls; real-time
/// bytes, F8 and up, on their own; running status filled in).
struct MIDIStream {
  private var current: [UInt8] = []
  private var running: UInt8 = 0
  private var sysex = false

  mutating func take(_ bytes: [UInt8]) -> [[UInt8]] {
    var out: [[UInt8]] = []
    for b in bytes {
      if b >= 0xF8 { out.append([b]); continue }
      if sysex {
        current.append(b)
        if b == 0xF7 { out.append(current); current = []; sysex = false }
        else if b & 0x80 != 0 { current = [b]; sysex = b == 0xF0 }   // (cut short by another status)
        continue
      }
      if b == 0xF0 { current = [b]; sysex = true; continue }
      if b & 0x80 != 0 {
        current = [b]
        running = b < 0xF0 ? b : 0
      } else {
        if current.isEmpty {
          guard running != 0 else { continue }
          current = [running]
        }
        current.append(b)
      }
      if current.count == Self.length(current[0]) { out.append(current); current = [] }
    }
    return out
  }

  static func length(_ status: UInt8) -> Int {
    switch status & 0xF0 {
    case 0xC0, 0xD0: return 2
    case 0xF0:
      switch status {
      case 0xF1, 0xF3: return 2
      case 0xF2: return 3
      default: return 1
      }
    default: return 3
    }
  }
}
