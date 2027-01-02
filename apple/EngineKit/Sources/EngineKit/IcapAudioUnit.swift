// The "iCap'n" plugin's audio unit (apple/PLUGIN.md): a MIDI processor (aumi) with the firmware
// in it. The host's MIDI goes into the engine as a pedal's USB port takes it, and what the engine
// sends comes back out the plugin's MIDI output, so in AUM, Loopy Pro or Cubasis it's a pedal
// without the pedal: route a controller to it and its output to the gear. The controllers' own
// traffic (their pads' lights, a MiniLab's screen: CONTROLLERS.md, "Where it goes") comes out a
// second output, "Controllers" (cable 1), to route to the controller, so a track recording the
// first records none of it; what the host sends on cable 1 goes in as the controllers'.
//
// The render block (the audio thread) does no more than move bytes: what came in this cycle
// into the engine's `fromHost` ring and what the engine sent out of `toHost`, each under a lock
// it only ever tries. A message it couldn't hand on (the engine had the lock) waits in a stash of
// its own for the next cycle. The engine runs on its own queue (IcapEngine).
//
// The rig is the host's: `fullState` holds what an upload left (the program and the config),
// so a project reopens with its rig. The engine is one a process, so instances of the plugin in
// one session share it, and its rig: the last state a host restores is the one that plays.

import AudioToolbox
import AVFoundation
import CoreAudioKit
import Foundation

final class IcapKernel {
  static let scratchSize = 4096
  let engine: IcapEngine
  var midiOut: AUMIDIOutputEventBlock?
  private let scratch = UnsafeMutablePointer<UInt8>.allocate(capacity: scratchSize)
  private let stash = UnsafeMutablePointer<UInt8>.allocate(capacity: scratchSize)   // (length, bytes)…
  private var stashed = 0

  init(engine: IcapEngine) { self.engine = engine }

  deinit {
    scratch.deallocate()
    stash.deallocate()
  }

  // ---- the audio thread ------------------------------------------------------------------

  func render(events head: UnsafePointer<AURenderEvent>?, at time: AUEventSampleTime) {
    flushStash()
    var ev = head
    while let e = ev {
      let type = e.pointee.head.eventType
      if type == .MIDI || type == .midiSysEx {
        let n = Int(e.pointee.MIDI.length)
        let data = UnsafeRawPointer(e).advanced(by: MemoryLayout<AUMIDIEvent>.offset(of: \AUMIDIEvent.data)!)
          .assumingMemoryBound(to: UInt8.self)
        if e.pointee.MIDI.cable == 1 { _ = engine.fromControllers.tryWrite(data, n) }   // (busy: dropped)
        else if stashed > 0 || !engine.fromHost.tryWrite(data, n) { keep(data, n) }
      }
      ev = UnsafePointer(e.pointee.head.next)
    }
    if let out = midiOut {
      engine.toHost.tryDrain(into: scratch, capacity: Self.scratchSize) { p, n in _ = out(time, 0, n, p) }
      engine.toControllers.tryDrain(into: scratch, capacity: Self.scratchSize) { p, n in _ = out(time, 1, n, p) }
    }
  }

  private func keep(_ p: UnsafePointer<UInt8>, _ n: Int) {
    guard n < 0x10000, stashed + n + 2 <= Self.scratchSize else { return }   // (full: dropped)
    stash[stashed] = UInt8(n >> 8); stash[stashed + 1] = UInt8(n & 0xFF)
    for k in 0..<n { stash[stashed + 2 + k] = p[k] }
    stashed += n + 2
  }

  private func flushStash() {
    var at = 0
    while at < stashed {
      let n = Int(stash[at]) << 8 | Int(stash[at + 1])
      if !engine.fromHost.tryWrite(stash + at + 2, n) { break }
      at += n + 2
    }
    if at == 0 { return }
    let left = stashed - at
    for k in 0..<left { stash[k] = stash[at + k] }
    stashed = left
  }
}

public final class IcapAudioUnit: AUAudioUnit {
  /// The board the plugin's engine runs: the STD10, so any rig runs, its screen and all. The
  /// editor takes it for This device, the host engine's STD10 with its footswitches not drawn
  /// (PLUGIN.md, "One device").
  public static let board = ""

  private let engine = IcapEngine.shared
  private let kernel: IcapKernel
  private var outputs: AUAudioUnitBusArray!

  public override init(componentDescription: AudioComponentDescription,
                       options: AudioComponentInstantiationOptions = []) throws {
    kernel = IcapKernel(engine: engine)
    try super.init(componentDescription: componentDescription, options: options)
    // (A MIDI processor has no audio, but hosts expect an output bus to pull.)
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [try AUAudioUnitBus(format: format)])
    maximumFramesToRender = 4096
    Self.bootOnce(engine)
  }

  /// The engine booted the first time a plugin's made in this process (the first-run rig, until a
  /// host restores a project's), and run from then on.
  private static let booting = NSLock()
  private static func bootOnce(_ engine: IcapEngine, program: Data? = nil, config: Data? = nil) {
    booting.lock()
    defer { booting.unlock() }
    if engine.booted && program == nil { return }
    engine.boot(board: board, program: program, config: config, id: engineID)
    engine.start()
  }

  /// The engine's unique ID (INFO's), the same each time on this device: an editor knows it as
  /// one pedal across sessions.
  static var engineID: [UInt8] {
    let key = "icapn-engine-id"
    if let d = UserDefaults.standard.data(forKey: key), d.count == 8 { return Array(d) }
    let id = (0..<8).map { _ in UInt8.random(in: 0...127) }
    UserDefaults.standard.set(Data(id), forKey: key)
    return id
  }

  public override var outputBusses: AUAudioUnitBusArray { outputs }
  public override var midiOutputNames: [String] { ["iCap'n", "Controllers"] }
  public override var supportsUserPresets: Bool { false }

  public override func allocateRenderResources() throws {
    try super.allocateRenderResources()
    kernel.midiOut = midiOutputEventBlock
  }

  public override func deallocateRenderResources() {
    kernel.midiOut = nil
    super.deallocateRenderResources()
  }

  public override var internalRenderBlock: AUInternalRenderBlock {
    let kernel = self.kernel
    return { _, timestamp, _, _, _, events, _ in
      kernel.render(events: events, at: AUEventSampleTime(timestamp.pointee.mSampleTime))
      return noErr
    }
  }

  // MARK: the host's project

  public override var fullState: [String: Any]? {
    get {
      var state = super.fullState ?? [:]
      let kept = engine.store()
      state["icapn.program"] = kept.program
      state["icapn.config"] = kept.config
      return state
    }
    set {
      super.fullState = newValue
      guard let s = newValue, let config = s["icapn.config"] as? Data, !config.isEmpty else { return }
      engine.stop()
      Self.bootOnce(engine, program: s["icapn.program"] as? Data ?? Data(), config: config)
    }
  }
}
