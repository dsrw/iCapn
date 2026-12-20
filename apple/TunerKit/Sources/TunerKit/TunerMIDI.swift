// The tuner's MIDI (TUNER.md): a pitch as the nearest note and how far off it
// is, what the AUv3 sends each reading (`TunerReporter`): the pedal's PITCH
// frame (SYSEX.md: F0 7D 49 43 2C <seq> [<note> <cents lo> <cents hi>] <crc> F7),
// and the pedal's TUNER message saying its tuner opened or closed (F0 7D 49 43 48
// <seq> <0|1> <crc> F7).

import Foundation

public enum TunerMIDI {
  /// A frequency as the nearest MIDI note and how far off it is in cents (-50 ... 50).
  public static func noteAndCents(hz: Double, a4: Double = 440) -> (note: Int, cents: Double) {
    let midi = 69 + 12 * log2(hz / a4)
    let note = Int(midi.rounded())
    return (note, (midi - Double(note)) * 100)
  }
}

/// What PITCH says: no pitch, or a note (MIDI number, A4 = 69) and how far
/// off it is in hundredths of a cent (+ sharp).
public enum PitchReading: Equatable {
  case none
  case note(Int, hundredths: Int)
}

/// The pedal's SysEx (SYSEX.md): its frames, TUNER and PITCH among them.
public enum PedalSysEx {
  public static let id: [UInt8] = [0x7D, 0x49, 0x43]
  public static let cmdTuner: UInt8 = 0x48
  public static let cmdPitch: UInt8 = 0x2C
  public static let pitchCenter = 8192    // PITCH's cents: 14-bit hundredths of a cent, offset binary
  public static let checkLen = 5
  public static let pitchMax = 15         // PITCH with a note; 12 with none

  /// CRC-32/ISO-HDLC (zlib's), as the pedal's frames carry it (src/icaptain/dfu/crc32.nim).
  public static func crc32(_ bytes: UnsafeBufferPointer<UInt8>) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for b in bytes {
      c ^= UInt32(b)
      for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }
    return c ^ 0xFFFF_FFFF
  }

  private static func check(_ m: UnsafeBufferPointer<UInt8>) -> Bool {
    let at = m.count - 1 - checkLen
    var check: UInt32 = 0
    for k in 0..<checkLen { check |= UInt32(m[at + k] & 0x7F) << (7 * UInt32(k)) }
    return check == crc32(UnsafeBufferPointer(rebasing: m[4..<at]))
  }

  /// A whole F0 ... F7 message: the tuner opened (true), closed (false), or
  /// not a TUNER frame (nil). Its check is checked.
  public static func tunerState(_ m: UnsafeBufferPointer<UInt8>) -> Bool? {
    guard m.count == 13, m[0] == 0xF0, m[12] == 0xF7, m[1] == id[0], m[2] == id[1], m[3] == id[2],
          m[4] == cmdTuner, m[6] <= 1 else { return nil }
    return check(m) ? m[6] == 1 : nil
  }

  public static func tunerState(_ m: [UInt8]) -> Bool? {
    m.withUnsafeBufferPointer { tunerState($0) }
  }

  /// PITCH, made in place (nothing allocated: the audio thread sends it): a
  /// note (0 ... 127) and its cents, or none (nil). `body` gets the frame.
  public static func withPitch(_ reading: (note: Int, cents: Double)?,
                               _ body: (UnsafeBufferPointer<UInt8>) -> Void) {
    var buf: (UInt64, UInt64) = (0, 0)
    withUnsafeMutableBytes(of: &buf) { raw in
      let f = raw.bindMemory(to: UInt8.self)
      f[0] = 0xF0; f[1] = id[0]; f[2] = id[1]; f[3] = id[2]; f[4] = cmdPitch; f[5] = 0
      var n = 6
      if let r = reading {
        let h = min(max(Int((r.cents * 100).rounded()), -pitchCenter), pitchCenter - 1) + pitchCenter
        f[6] = UInt8(min(max(r.note, 0), 127)); f[7] = UInt8(h & 0x7F); f[8] = UInt8(h >> 7)
        n = 9
      }
      var crc = crc32(UnsafeBufferPointer(rebasing: f[4..<n]))
      for _ in 0..<checkLen { f[n] = UInt8(crc & 0x7F); crc >>= 7; n += 1 }
      f[n] = 0xF7
      body(UnsafeBufferPointer(rebasing: f[0...n]))
    }
  }

  public static func pitchFrame(_ reading: (note: Int, cents: Double)?) -> [UInt8] {
    var out: [UInt8] = []
    withPitch(reading) { out = Array($0) }
    return out
  }

  /// A whole F0 ... F7 message: what PITCH says, or nil (not one, or garbled).
  public static func pitchReading(_ m: [UInt8]) -> PitchReading? {
    m.withUnsafeBufferPointer { m in
      guard m.count == 12 || m.count == pitchMax, m[0] == 0xF0, m[m.count - 1] == 0xF7,
            m[1] == id[0], m[2] == id[1], m[3] == id[2], m[4] == cmdPitch, check(m) else { return nil }
      if m.count == 12 { return PitchReading.none }
      return .note(Int(m[6]), hundredths: (Int(m[7]) | Int(m[8]) << 7) - pitchCenter)
    }
  }
}

/// Collects SysEx bytes, however they come in pieces, into whole messages: a
/// fixed buffer, nothing allocated (it runs on the audio thread).
public struct SysExAssembler {
  public static let capacity = 32         // TUNER is 13 bytes; longer ones are dropped
  private var buf: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
  private var n = 0
  private var active = false

  public init() {}

  /// One byte in; `whole` gets each complete F0 ... F7 message that fits.
  public mutating func feed(_ b: UInt8, _ whole: (UnsafeBufferPointer<UInt8>) -> Void) {
    if b >= 0xF8 { return }                          // real-time: passes through
    if b == 0xF0 { active = true; n = 0 }
    else if !active { return }
    else if b & 0x80 != 0 && b != 0xF7 { active = false; return }   // another status: abandoned
    if n >= SysExAssembler.capacity { active = false; return }
    withUnsafeMutableBytes(of: &buf) { $0[n] = b }
    n += 1
    if b == 0xF7 {
      active = false
      let count = n
      withUnsafeBytes(of: &buf) { raw in
        whole(UnsafeBufferPointer(start: raw.bindMemory(to: UInt8.self).baseAddress, count: count))
      }
    }
  }
}

/// What the AUv3 sends from its readings: PITCH, each reading (about 25 a
/// second), with the note and its cents, or no pitch. A gap in the readings
/// while a note sounds (a few missed: about 0.3 s at 25 a second) keeps quiet,
/// so the pedal shows the last; then, and with nothing sounding, no pitch each
/// reading; the tuner closing: no pitch. Nothing allocated (it runs on the
/// audio thread): frames go to `send`.
public struct TunerReporter {
  /// Readings in a row with no pitch before a sounding note's let go (about 0.3 s at 25 a second).
  public var missesToRelease = 8
  public private(set) var sounding = false
  private var misses = 0

  public init() {}

  public typealias Send = (UnsafeBufferPointer<UInt8>) -> Void

  public mutating func reading(_ hz: Double?, _ send: Send) {
    let r = hz.map { TunerMIDI.noteAndCents(hz: $0) }
    guard let r = r, (0...127).contains(r.note) else {
      misses += 1
      if !sounding || misses >= missesToRelease { release(send) }
      return
    }
    misses = 0
    sounding = true
    PedalSysEx.withPitch(r, send)
  }

  /// No pitch (the tuner closed, or nothing heard).
  public mutating func release(_ send: Send) {
    misses = 0
    sounding = false
    PedalSysEx.withPitch(nil, send)
  }
}
