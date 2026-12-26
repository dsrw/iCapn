// Universal MIDI Packets (UMP) and MIDI 1.0 bytes, both ways, for the bridge's
// CoreMIDI layer (SysExBridge.swift): CoreMIDI's event lists carry UMP, the bridge
// works on bytes. Plain Swift, no CoreMIDI, so the tests run it.
//
// From the MIDI Association's "Universal MIDI Packet (UMP) Format and MIDI 2.0
// Protocol" (M2-104-UM): a message's type is its first word's top 4 bits, which
// say how many words it is; MIDI 1.0's own messages are type 1 (system), 2
// (channel voice) and 3 (SysEx, 7-bit: up to 6 bytes a message, its status
// saying complete, start, continue or end).

public enum UMP {
  /// How many 32-bit words a message of each type is (M2-104-UM, "Message Types").
  static let words: [Int] = [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4]

  static let sysExComplete: UInt32 = 0, sysExStart: UInt32 = 1, sysExContinue: UInt32 = 2, sysExEnd: UInt32 = 3

  /// The MIDI 1.0 bytes of `count` words of UMP: system and channel voice
  /// messages as their bytes, SysEx's pieces with F0 at a start and F7 at an
  /// end (so a message split across event lists comes out split: put it back
  /// together with `SysExStream`). Other types (MIDI 2.0's, utility, flex data)
  /// give nothing: with the port asking for MIDI 1.0, CoreMIDI sends none of them.
  public static func bytes(_ w: UnsafeBufferPointer<UInt32>, into out: inout [UInt8]) {
    var i = 0
    while i < w.count {
      let w0 = w[i]
      let type = Int(w0 >> 28)
      let n = words[type]
      defer { i += n }
      if i + n > w.count { return }                  // (cut short: dropped)
      switch type {
      case 1:
        let status = UInt8((w0 >> 16) & 0xFF)
        out.append(status)
        switch status {
        case 0xF1, 0xF3: out.append(UInt8((w0 >> 8) & 0x7F))
        case 0xF2: out.append(UInt8((w0 >> 8) & 0x7F)); out.append(UInt8(w0 & 0x7F))
        default: break
        }
      case 2:
        let status = UInt8((w0 >> 16) & 0xFF)
        out.append(status)
        out.append(UInt8((w0 >> 8) & 0x7F))
        if status & 0xE0 != 0xC0 { out.append(UInt8(w0 & 0x7F)) }   // (C0, D0: one data byte)
      case 3:
        let w1 = w[i + 1]
        let status = (w0 >> 20) & 0xF
        let count = min(Int((w0 >> 16) & 0xF), 6)
        let data: [UInt32] = [w0 >> 8, w0, w1 >> 24, w1 >> 16, w1 >> 8, w1]
        if status == sysExComplete || status == sysExStart { out.append(0xF0) }
        for k in 0..<count { out.append(UInt8(data[k] & 0x7F)) }
        if status == sysExComplete || status == sysExEnd { out.append(0xF7) }
      default:
        break
      }
    }
  }

  public static func bytes(_ w: [UInt32]) -> [UInt8] {
    var out: [UInt8] = []
    w.withUnsafeBufferPointer { bytes($0, into: &out) }
    return out
  }

  /// A whole SysEx message (F0 ... F7) as UMP SysEx messages (two words each,
  /// group 0): complete if its body is 6 bytes or fewer, else a start, as many
  /// continues as it takes and an end.
  public static func sysEx(_ m: [UInt8], group: UInt32 = 0) -> [UInt32] {
    guard m.count >= 2, m.first == 0xF0, m.last == 0xF7 else { return [] }
    let body = Array(m[1..<(m.count - 1)])
    var out: [UInt32] = []
    var at = 0
    repeat {
      let n = min(6, body.count - at)
      let first = at == 0, last = at + n == body.count
      let status = first && last ? sysExComplete : first ? sysExStart : last ? sysExEnd : sysExContinue
      var b = [UInt32](repeating: 0, count: 6)
      for k in 0..<n { b[k] = UInt32(body[at + k] & 0x7F) }
      out.append(0x3 << 28 | (group & 0xF) << 24 | status << 20 | UInt32(n) << 16 | b[0] << 8 | b[1])
      out.append(b[2] << 24 | b[3] << 16 | b[4] << 8 | b[5])
      at += n
    } while at < body.count
    return out
  }

  /// `sysEx`'s messages in runs to send one at a time (an event list each),
  /// each carrying at most `maxBytes` of the message's body: hardware has
  /// taken 256-byte packets (AUM's note on sending SysEx to hardware), so the
  /// bridge stays under that.
  public static func sysExRuns(_ m: [UInt8], maxBytes: Int = 252) -> [[UInt32]] {
    let all = sysEx(m)
    let perRun = max(1, maxBytes / 6) * 2           // (two words a message, 6 bytes each)
    return stride(from: 0, to: all.count, by: perRun).map { Array(all[$0..<min($0 + perRun, all.count)]) }
  }
}

/// A source's MIDI 1.0 bytes, however they come in pieces, as whole SysEx
/// messages (F0 ... F7). Real-time bytes (F8 ... FF) inside one are skipped;
/// another status byte cuts it short (dropped); everything outside SysEx
/// (notes, CCs, ...) is counted and dropped. Longer than `maxLength`: dropped.
public struct SysExStream {
  public static let maxLength = 65_536
  public private(set) var message: [UInt8] = []
  public private(set) var active = false
  public private(set) var otherBytes = 0          // bytes outside SysEx (notes, CCs, clock, ...)
  public private(set) var dropped = 0             // messages cut short or too long

  public init() {}

  public mutating func feed<S: Sequence>(_ bytes: S, _ whole: ([UInt8]) -> Void) where S.Element == UInt8 {
    for b in bytes {
      if b >= 0xF8 { if !active { otherBytes += 1 }; continue }
      if b == 0xF0 {
        if active { dropped += 1 }
        active = true
        message = [b]
        continue
      }
      guard active else { otherBytes += 1; continue }
      if b == 0xF7 {
        message.append(b)
        active = false
        whole(message)
        message = []
        continue
      }
      if b & 0x80 != 0 {                             // another status: cut short
        active = false
        message = []
        dropped += 1
        otherBytes += 1
        continue
      }
      if message.count >= SysExStream.maxLength {
        active = false
        message = []
        dropped += 1
        continue
      }
      message.append(b)
    }
  }
}
