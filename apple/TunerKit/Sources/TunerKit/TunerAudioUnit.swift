// The tuner's AUv3 (TUNER.md): an audio effect with MIDI in and out (a
// "music effect", aumf, so hosts give it MIDI in) for AUM, Loopy Pro and the
// like. It listens on its MIDI input for the pedal's TUNER message; while the
// pedal says its tuner is open, it finds the pitch of what it hears and sends
// it on its MIDI output as PITCH (SysEx: the note and its cents, or no pitch),
// which the pedal's tuner shows. While it's closed (the start), it's bypassed: the audio goes
// through untouched and nothing is analyzed or sent. The audio always goes
// through untouched; it never mutes.
//
// It's also the plugin's SysEx bridge (SysExBridge.swift, BridgeHub.swift): while
// that's on, what the pedal says about its tuner also comes straight from the
// pedal (a host that drops SysEx never passes TUNER to the plugin), and PITCH also
// goes straight to the pedal, besides the plugin's MIDI output (TUNER.md, "The bridge").
//
// Threads: the render block (the audio thread) passes the audio on, reads the
// MIDI coming in, and, while open, copies the first channel into a ring and
// sends what the reporter says. A thread of its own detects the pitch (YIN,
// TunerKit) about 25 times a second, woken by the render block when there's a
// new 40 ms of audio: while closed it's never woken, so it costs nothing. They
// share the ring and the latest reading under a lock the audio thread only
// ever tries (never waits on). PITCH's direct copy goes the same way: the audio
// thread leaves the latest frame for a sender thread (CoreMIDI's sends aren't for
// the audio thread), and the bridge leaves the pedal's TUNER for the audio thread.

import AudioToolbox
import AVFoundation
import CoreAudio

final class TunerKernel {
  static let window = 2048           // ~43 ms at 48 kHz
  static let ringSize = 4096

  // Shared, under `lock` (the audio thread only tries it).
  private let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
  private let ring = UnsafeMutablePointer<Float>.allocate(capacity: ringSize)
  private var written = 0                 // samples written into the ring, ever
  private var reading: Double = 0         // the latest pitch, Hz (0: none)
  private var readingSeq = 0              // ...counted, so each is reported once

  // The audio thread's own.
  private var assembler = SysExAssembler()
  private var reporter = TunerReporter()
  private var reportedSeq = 0
  private var sinceWake = 0
  private(set) var open = false           // the pedal's tuner is up
  var bypassed = false                    // the host's bypass: not analyzed either
  var midiOut: AUMIDIOutputEventBlock?
  private var directOn = false            // PITCH's direct copy wanted (the bridge's): set by start
  /// Render cycles so far (the heartbeat reads it; nothing waits on it).
  let cycles = UnsafeMutablePointer<Int>.allocate(capacity: 1)

  // The bridge's TUNER, for the audio thread (it only tries the lock).
  private let pendingLock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
  private var pendingOpen: Int8 = -1      // -1 nothing new, 0 closed, 1 opened

  // PITCH's direct copy, for the sender thread: the latest frame (each is the whole reading).
  private let outLock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
  private let outFrame = UnsafeMutablePointer<UInt8>.allocate(capacity: 16)
  private var outCount = 0
  private var outSeq = 0
  private let outWake = DispatchSemaphore(value: 0)

  // The detecting thread's own.
  private var detector = PitchDetector(sampleRate: 48_000, window: window)
  private let wake = DispatchSemaphore(value: 0)
  // (Each thread holds its run and its semaphore: woken to stop, it touches nothing else.)
  private final class Run {
    private let lock = NSLock()
    private var _stopping = false
    var stopping: Bool {
      get { lock.lock(); defer { lock.unlock() }; return _stopping }
      set { lock.lock(); _stopping = newValue; lock.unlock() }
    }
  }
  private var run: Run?                   // the threads' (each start a new one: a stopped one's never woken again)
  private var hop = 1920                  // samples between readings (40 ms: 25 a second)
  private let snapshot = UnsafeMutablePointer<Float>.allocate(capacity: window)

  init() {
    lock.initialize(to: os_unfair_lock())
    pendingLock.initialize(to: os_unfair_lock())
    outLock.initialize(to: os_unfair_lock())
    cycles.initialize(to: 0)
    ring.initialize(repeating: 0, count: Self.ringSize)
    snapshot.initialize(repeating: 0, count: Self.window)
  }

  deinit {
    stop()
    lock.deallocate()
    pendingLock.deallocate()
    outLock.deallocate()
    outFrame.deallocate()
    cycles.deallocate()
    ring.deallocate()
    snapshot.deallocate()
  }

  /// `direct`: where PITCH's direct copy goes (the bridge), called on the sender thread.
  func start(sampleRate: Double, direct: (([UInt8]) -> Void)? = nil) {
    stop()
    detector = PitchDetector(sampleRate: sampleRate, window: Self.window)
    hop = max(256, Int(sampleRate / 25))
    let r = Run()
    run = r
    let w = wake, o = outWake
    let t = Thread { [unowned self] in self.detecting(r, w) }
    t.name = "iCap'n tuner"
    t.qualityOfService = .userInteractive
    t.start()
    directOn = direct != nil
    if let direct = direct {
      let s = Thread { [unowned self] in self.sending(r, o, direct) }
      s.name = "iCap'n tuner to the pedal"
      s.qualityOfService = .userInteractive
      s.start()
    }
  }

  func stop() {
    guard let r = run else { return }
    r.stopping = true
    wake.signal()
    outWake.signal()
    run = nil
  }

  /// The bridge heard the pedal's TUNER (any thread): the audio thread takes it next cycle.
  func pedalSaid(_ open: Bool) {
    os_unfair_lock_lock(pendingLock)
    pendingOpen = open ? 1 : 0
    os_unfair_lock_unlock(pendingLock)
  }

  private func sending(_ r: Run, _ wake: DispatchSemaphore, _ direct: ([UInt8]) -> Void) {
    var sent = 0
    var frame = [UInt8](repeating: 0, count: 16)
    while true {
      wake.wait()
      if r.stopping { return }
      os_unfair_lock_lock(outLock)
      let seq = outSeq, n = outCount
      for k in 0..<n { frame[k] = outFrame[k] }
      os_unfair_lock_unlock(outLock)
      if seq == sent { continue }
      sent = seq
      direct(Array(frame[0..<n]))
    }
  }

  private func detecting(_ r: Run, _ wake: DispatchSemaphore) {
    while true {
      wake.wait()
      if r.stopping { return }
      os_unfair_lock_lock(lock)
      let end = written
      for i in 0..<Self.window {
        snapshot[i] = ring[(end - Self.window + i + 2 * Self.ringSize) % Self.ringSize]
      }
      os_unfair_lock_unlock(lock)
      let hz = detector.pitch(UnsafeBufferPointer(start: snapshot, count: Self.window)) ?? 0
      os_unfair_lock_lock(lock)
      reading = hz
      readingSeq += 1
      os_unfair_lock_unlock(lock)
    }
  }

  // ---- the audio thread ------------------------------------------------------------------

  /// The MIDI coming in this render cycle: the pedal's TUNER message opens or
  /// closes the tuner; nothing else is read.
  func events(_ head: UnsafePointer<AURenderEvent>?, at time: AUEventSampleTime) {
    cycles.pointee &+= 1
    if os_unfair_lock_trylock(pendingLock) {
      let p = pendingOpen
      pendingOpen = -1
      os_unfair_lock_unlock(pendingLock)
      if p >= 0 { setOpen(p == 1, at: time) }
    }
    var ev = head
    while let e = ev {
      let type = e.pointee.head.eventType
      if type == .MIDI || type == .midiSysEx {
        let length = Int(e.pointee.MIDI.length)
        let data = UnsafeRawPointer(e).advanced(by: MemoryLayout<AUMIDIEvent>.offset(of: \AUMIDIEvent.data)!)
          .assumingMemoryBound(to: UInt8.self)
        for k in 0..<length {
          assembler.feed(data[k]) { msg in
            if let state = PedalSysEx.tunerState(msg) { self.setOpen(state, at: time) }
          }
        }
      }
      ev = UnsafePointer(e.pointee.head.next)
    }
  }

  private func setOpen(_ state: Bool, at time: AUEventSampleTime) {
    if state == open { return }
    open = state
    sinceWake = 0
    if !state { reporter.release { self.send($0, at: time) } }
  }

  /// What came in (already passed through to the output, untouched): while
  /// open, its loudest channel in this block goes to the detector (a guitar on
  /// either side of a stereo track tunes; never summed, which out-of-phase sides
  /// would cancel); the latest reading goes out.
  func listen(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int, at time: AUEventSampleTime) {
    guard open, !bypassed else { return }
    let abl = UnsafeMutableAudioBufferListPointer(buffers)
    // Channel k: buffer k (deinterleaved), or every nth sample of the one buffer.
    let interleaved = abl.count == 1 ? max(1, Int(abl[0].mNumberChannels)) : 1
    let channels = abl.count == 1 ? interleaved : abl.count
    var best: UnsafeMutablePointer<Float>?
    var bestEnergy: Float = -1
    for c in 0..<channels {
      guard let d = abl[abl.count == 1 ? 0 : c].mData else { continue }
      let x = d.assumingMemoryBound(to: Float.self) + (abl.count == 1 ? c : 0)
      var e: Float = 0
      for i in 0..<frames { e += x[i * interleaved] * x[i * interleaved] }
      if e > bestEnergy { bestEnergy = e; best = x }
    }
    guard let x = best else { return }
    guard os_unfair_lock_trylock(lock) else { return }              // (busy: this cycle's skipped)
    var w = written
    for i in 0..<frames {
      ring[w % Self.ringSize] = x[i * interleaved]
      w += 1
    }
    written = w
    let fresh = readingSeq != reportedSeq
    let hz = reading
    reportedSeq = readingSeq
    os_unfair_lock_unlock(lock)
    if fresh { reporter.reading(hz > 0 ? hz : nil) { self.send($0, at: time) } }
    sinceWake += frames
    if sinceWake >= hop {
      sinceWake = 0
      wake.signal()
    }
  }

  private func send(_ frame: UnsafeBufferPointer<UInt8>, at time: AUEventSampleTime) {
    guard let p = frame.baseAddress else { return }
    if let out = midiOut { _ = out(time, 0, frame.count, p) }
    if directOn, frame.count <= 16, os_unfair_lock_trylock(outLock) {   // (busy: the next reading's 40 ms off)
      for k in 0..<frame.count { outFrame[k] = p[k] }
      outCount = frame.count
      outSeq += 1
      os_unfair_lock_unlock(outLock)
      outWake.signal()
    }
  }
}

/// The input, when it has fewer channels than the output (a mono track with a
/// stereo insert after it, as Cubasis has it): pulled into a buffer of its own,
/// then copied to every output channel (its last channel to the rest).
final class Upmix {
  var input: AVAudioPCMBuffer?
}

public final class TunerAudioUnit: AUAudioUnit, BridgeHubClient {
  /// The bridge new instances use instead of the shared one (the tests': a fake MIDI layer).
  public static var hubForNewUnits: BridgeHub?
  public let hub: BridgeHub
  private let kernel = TunerKernel()
  private let upmix = Upmix()
  private var inputBus: AUAudioUnitBus!
  private var outputBus: AUAudioUnitBus!
  private var inputs: AUAudioUnitBusArray!
  private var outputs: AUAudioUnitBusArray!

  public override init(componentDescription: AudioComponentDescription,
                       options: AudioComponentInstantiationOptions = []) throws {
    hub = Self.hubForNewUnits ?? .shared
    try super.init(componentDescription: componentDescription, options: options)
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    inputBus = try AUAudioUnitBus(format: format)
    outputBus = try AUAudioUnitBus(format: format)
    inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inputBus])
    outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outputBus])
    maximumFramesToRender = 4096
    hub.attach(self)
  }

  deinit { hub.detach(self) }

  // BridgeHubClient
  public func pedalTuner(_ open: Bool) { kernel.pedalSaid(open) }
  public var audioCycles: Int { kernel.cycles.pointee }

  public override var inputBusses: AUAudioUnitBusArray { inputs }
  public override var outputBusses: AUAudioUnitBusArray { outputs }
  public override var channelCapabilities: [NSNumber]? { [-1, -1, 1, 2] }   // as many out as in, or mono to stereo
  public override var canProcessInPlace: Bool { true }
  public override var midiOutputNames: [String] { ["Tuner"] }
  public override var shouldBypassEffect: Bool {
    didSet { kernel.bypassed = shouldBypassEffect }
  }

  public override func allocateRenderResources() throws {
    let ins = inputBus.format.channelCount, outs = outputBus.format.channelCount
    if ins == 0 || ins > outs {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FailedInitialization))
    }
    try super.allocateRenderResources()
    upmix.input = ins < outs ? AVAudioPCMBuffer(pcmFormat: inputBus.format, frameCapacity: maximumFramesToRender) : nil
    kernel.midiOut = midiOutputEventBlock
    let hub = self.hub
    kernel.start(sampleRate: outputBus.format.sampleRate, direct: { [weak hub] in hub?.toPedal($0) })
  }

  public override func deallocateRenderResources() {
    kernel.stop()
    kernel.midiOut = nil
    upmix.input = nil
    super.deallocateRenderResources()
  }

  public override var internalRenderBlock: AUInternalRenderBlock {
    let kernel = self.kernel
    let upmix = self.upmix
    return { _, timestamp, frames, _, output, events, pullInput in
      guard let pullInput = pullInput else { return kAudioUnitErr_NoConnection }
      var flags = AudioUnitRenderActionFlags()
      let time = AUEventSampleTime(timestamp.pointee.mSampleTime)
      if let inBuf = upmix.input {
        // Fewer channels in than out: the input into its own buffer, then each
        // output channel a copy of it (the last input channel for the rest).
        if frames > inBuf.frameCapacity { return kAudioUnitErr_TooManyFramesToProcess }
        let inList = UnsafeMutableAudioBufferListPointer(inBuf.mutableAudioBufferList)
        for k in 0..<inList.count { inList[k].mDataByteSize = frames * 4 }
        let err = pullInput(&flags, timestamp, frames, 0, inBuf.mutableAudioBufferList)
        if err != noErr { return err }
        let outList = UnsafeMutableAudioBufferListPointer(output)
        for k in 0..<outList.count {
          guard let src = inList[min(k, inList.count - 1)].mData else { continue }
          if outList[k].mData == nil { outList[k].mData = src }   // (the host's asking for ours)
          else { memcpy(outList[k].mData!, src, Int(frames) * 4) }
          outList[k].mDataByteSize = frames * 4
        }
        kernel.events(events, at: time)
        kernel.listen(inBuf.mutableAudioBufferList, frames: Int(frames), at: time)
        return noErr
      }
      // Through, untouched: the input rendered straight into the output (in place).
      let err = pullInput(&flags, timestamp, frames, 0, output)
      if err != noErr { return err }
      kernel.events(events, at: time)
      kernel.listen(output, frames: Int(frames), at: time)
      return noErr
    }
  }
}
