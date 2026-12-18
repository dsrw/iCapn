// The tuner's MIDI (TUNER.md): a pitch as the nearest note plus a 14-bit pitch
// bend (the pedal's default bend range, ±2 semitones), what the AUv3 sends
// each reading (`TunerReporter`), and the pedal's TUNER message saying its
// tuner opened or closed (SYSEX.md: F0 7D 49 43 48 <seq> <0|1> <crc> F7).

import Foundation

public enum TunerMIDI {
  public static let bendCentre = 8192
  public static let bendRangeCents = 200.0

  /// A frequency as the nearest MIDI note, how far off it is in cents
  /// (-50 ... 50), and the 14-bit bend that says so at ±2 semitones.
  public static func noteAndBend(hz: Double, a4: Double = 440) -> (note: Int, cents: Double, bend: Int) {
    let midi = 69 + 12 * log2(hz / a4)
    let note = Int(midi.rounded())
    let cents = (midi - Double(note)) * 100
    let bend = bendCentre + Int((cents / bendRangeCents * 8192).rounded())
    return (note, cents, min(max(bend, 0), 16383))
  }
}

/// The pedal's SysEx (SYSEX.md): its frames, and TUNER among them.
public enum PedalSysEx {
  public static let id: [UInt8] = [0x7D, 0x49, 0x43]
  public static let cmdTuner: UInt8 = 0x48
  public static let checkLen = 5

  /// CRC-32/ISO-HDLC (zlib's), as the pedal's frames carry it (src/icaptain/dfu/crc32.nim).
  public static func crc32(_ bytes: UnsafeBufferPointer<UInt8>) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for b in bytes {
      c ^= UInt32(b)
      for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }
    return c ^ 0xFFFF_FFFF
  }

  /// A whole F0 ... F7 message: the tuner opened (true), closed (false), or
  /// not a TUNER frame (nil). Its check is checked.
  public static func tunerState(_ m: UnsafeBufferPointer<UInt8>) -> Bool? {
    guard m.count == 13, m[0] == 0xF0, m[12] == 0xF7, m[1] == id[0], m[2] == id[1], m[3] == id[2],
          m[4] == cmdTuner, m[6] <= 1 else { return nil }
    var check: UInt32 = 0
    for k in 0..<checkLen { check |= UInt32(m[7 + k] & 0x7F) << (7 * UInt32(k)) }
    let crc = crc32(UnsafeBufferPointer(rebasing: m[4...6]))
    return check == crc ? m[6] == 1 : nil
  }

  public static func tunerState(_ m: [UInt8]) -> Bool? {
    m.withUnsafeBufferPointer { tunerState($0) }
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

/// What the AUv3 sends from its readings: the note, held, and a bend each
/// reading (so the pedal hears it's still there); a new note: the old one let
/// go first; a while with no reading, or the tuner closing: let go. Nothing
/// allocated (it runs on the audio thread): messages go to `send`.
public struct TunerReporter {
  public var channel: UInt8 = 0            // MIDI channel 1
  /// Readings in a row with no pitch before the note's let go (about 0.3 s at 25 a second).
  public var missesToRelease = 8
  public private(set) var held: Int = -1
  private var misses = 0

  public init() {}

  public typealias Send = (UInt8, UInt8, UInt8) -> Void

  public mutating func reading(_ hz: Double?, _ send: Send) {
    guard let hz = hz else {
      misses += 1
      if held >= 0 && misses >= missesToRelease { release(send) }
      return
    }
    misses = 0
    let r = TunerMIDI.noteAndBend(hz: hz)
    guard (0...127).contains(r.note) else { return }
    send(0xE0 | channel, UInt8(r.bend & 0x7F), UInt8(r.bend >> 7))
    if r.note != held {
      if held >= 0 { send(0x80 | channel, UInt8(held), 0) }
      held = r.note
      send(0x90 | channel, UInt8(r.note), 100)
    }
  }

  /// Let go of the note (the tuner closed, or nothing heard): the bend back to the middle.
  public mutating func release(_ send: Send) {
    misses = 0
    guard held >= 0 else { return }
    send(0x80 | channel, UInt8(held), 0)
    send(0xE0 | channel, UInt8(TunerMIDI.bendCentre & 0x7F), UInt8(TunerMIDI.bendCentre >> 7))
    held = -1
  }
}
