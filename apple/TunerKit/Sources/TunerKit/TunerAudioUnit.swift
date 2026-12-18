// The tuner's AUv3 (TUNER.md): an audio effect with MIDI in and out (a
// "music effect", aumf, so hosts give it MIDI in) for AUM, Loopy Pro and the
// like. It listens on its MIDI input for the pedal's TUNER message; while the
// pedal says its tuner is open, it finds the pitch of what it hears and sends
// it on its MIDI output as a note and a 14-bit pitch bend, which the pedal's
// tuner shows. While it's closed (the start), it's bypassed: the audio goes
// through untouched and nothing is analysed or sent. The audio always goes
// through untouched; it never mutes.
//
// Threads: the render block (the audio thread) passes the audio on, reads the
// MIDI coming in, and, while open, copies the first channel into a ring and
// sends what the reporter says. A thread of its own detects the pitch (YIN,
// TunerKit) about 25 times a second, woken by the render block when there's a
// new 40 ms of audio: while closed it's never woken, so it costs nothing. They
// share the ring and the latest reading under a lock the audio thread only
// ever tries (never waits on).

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
  var bypassed = false                    // the host's bypass: not analysed either
  var midiOut: AUMIDIOutputEventBlock?

  // The detecting thread's own.
  private var detector = PitchDetector(sampleRate: 48_000, window: window)
  private let wake = DispatchSemaphore(value: 0)
  private var thread: Thread?
  private var stopping = false
  private var hop = 1920                  // samples between readings (40 ms: 25 a second)
  private let snapshot = UnsafeMutablePointer<Float>.allocate(capacity: window)

  init() {
    lock.initialize(to: os_unfair_lock())
    ring.initialize(repeating: 0, count: Self.ringSize)
    snapshot.initialize(repeating: 0, count: Self.window)
  }

  deinit {
    stop()
    lock.deallocate()
    ring.deallocate()
    snapshot.deallocate()
  }

  func start(sampleRate: Double) {
    stop()
    detector = PitchDetector(sampleRate: sampleRate, window: Self.window)
    hop = max(256, Int(sampleRate / 25))
    stopping = false
    let t = Thread { [unowned self] in self.detecting() }
    t.name = "iCap'n tuner"
    t.qualityOfService = .userInteractive
    thread = t
    t.start()
  }

  func stop() {
    guard thread != nil else { return }
    stopping = true
    wake.signal()
    thread = nil
  }

  private func detecting() {
    while true {
      wake.wait()
      if stopping { return }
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
    if !state { reporter.release { self.send($0, $1, $2, at: time) } }
  }

  /// What came in (already passed through to the output, untouched): while
  /// open, its first channel goes to the detector; the latest reading goes out.
  func listen(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int, at time: AUEventSampleTime) {
    guard open, !bypassed else { return }
    let abl = UnsafeMutableAudioBufferListPointer(buffers)
    guard let first = abl.first, let data = first.mData else { return }
    let x = data.assumingMemoryBound(to: Float.self)
    let stride = abl.count == 1 ? Int(first.mNumberChannels) : 1   // (interleaved: every nth)
    guard os_unfair_lock_trylock(lock) else { return }              // (busy: this cycle's skipped)
    var w = written
    for i in 0..<frames {
      ring[w % Self.ringSize] = x[i * stride]
      w += 1
    }
    written = w
    let fresh = readingSeq != reportedSeq
    let hz = reading
    reportedSeq = readingSeq
    os_unfair_lock_unlock(lock)
    if fresh { reporter.reading(hz > 0 ? hz : nil) { self.send($0, $1, $2, at: time) } }
    sinceWake += frames
    if sinceWake >= hop {
      sinceWake = 0
      wake.signal()
    }
  }

  private func send(_ a: UInt8, _ b: UInt8, _ c: UInt8, at time: AUEventSampleTime) {
    guard let out = midiOut else { return }
    var bytes = (a, b, c)
    withUnsafePointer(to: &bytes) { p in
      p.withMemoryRebound(to: UInt8.self, capacity: 3) { _ = out(time, 0, 3, $0) }
    }
  }
}

public final class TunerAudioUnit: AUAudioUnit {
  private let kernel = TunerKernel()
  private var inputBus: AUAudioUnitBus!
  private var outputBus: AUAudioUnitBus!
  private var inputs: AUAudioUnitBusArray!
  private var outputs: AUAudioUnitBusArray!

  public override init(componentDescription: AudioComponentDescription,
                       options: AudioComponentInstantiationOptions = []) throws {
    try super.init(componentDescription: componentDescription, options: options)
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    inputBus = try AUAudioUnitBus(format: format)
    outputBus = try AUAudioUnitBus(format: format)
    inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inputBus])
    outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outputBus])
    maximumFramesToRender = 4096
  }

  public override var inputBusses: AUAudioUnitBusArray { inputs }
  public override var outputBusses: AUAudioUnitBusArray { outputs }
  public override var channelCapabilities: [NSNumber]? { [-1, -1] }   // as many out as in
  public override var canProcessInPlace: Bool { true }
  public override var midiOutputNames: [String] { ["Tuner"] }
  public override var shouldBypassEffect: Bool {
    didSet { kernel.bypassed = shouldBypassEffect }
  }

  public override func allocateRenderResources() throws {
    if inputBus.format.channelCount != outputBus.format.channelCount {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FailedInitialization))
    }
    try super.allocateRenderResources()
    kernel.midiOut = midiOutputEventBlock
    kernel.start(sampleRate: outputBus.format.sampleRate)
  }

  public override func deallocateRenderResources() {
    kernel.stop()
    kernel.midiOut = nil
    super.deallocateRenderResources()
  }

  public override var internalRenderBlock: AUInternalRenderBlock {
    let kernel = self.kernel
    return { _, timestamp, frames, _, output, events, pullInput in
      guard let pullInput = pullInput else { return kAudioUnitErr_NoConnection }
      var flags = AudioUnitRenderActionFlags()
      // Through, untouched: the input rendered straight into the output (in place).
      let err = pullInput(&flags, timestamp, frames, 0, output)
      if err != noErr { return err }
      let time = AUEventSampleTime(timestamp.pointee.mSampleTime)
      kernel.events(events, at: time)
      kernel.listen(output, frames: Int(frames), at: time)
      return noErr
    }
  }
}
