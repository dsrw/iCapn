// icapn-upload: talk to the pedal over the iCap'n SysEx protocol (SYSEX.md)
// from a Mac.
//
//   swiftc -O tools/icapn-upload.swift -o build/icapn-upload
//   build/icapn-upload <port>                    INFO: what's stored
//   build/icapn-upload <port> read config f      read the pedal's config into f
//   build/icapn-upload <port> read rules f       ...or its rules program
//   build/icapn-upload <port> send out           upload out.rules (or clear the
//                                                program if there's none), then out.cfg
//                                                (from `rulesc split`)
//   build/icapn-upload <port> rules prog.bin     upload a rules program alone
//   build/icapn-upload <port> config blob        upload a config_blob alone
//   build/icapn-upload <port> clear              remove the rules program
//   build/icapn-upload <port> reboot
//
// <port> is part of the MIDI port name, e.g. "icap". Each frame waits for its
// ACK; a lost reply is resent, and a NAK 3 resumes from the offset the pedal
// asks for.
import CoreMIDI
import Foundation

// --- the protocol ----------------------------------------------------------------

let sysexId: [UInt8] = [0x7D, 0x49, 0x43]
let chunkBytes = 256

func pack7(_ d: ArraySlice<UInt8>) -> [UInt8] {
  var out: [UInt8] = []
  var i = d.startIndex
  while i < d.endIndex {
    let n = min(7, d.endIndex - i)
    var hi: UInt8 = 0
    for k in 0..<n where d[i + k] & 0x80 != 0 { hi |= UInt8(1 << k) }
    out.append(hi)
    for k in 0..<n { out.append(d[i + k] & 0x7F) }
    i += n
  }
  return out
}

func unpack7(_ d: ArraySlice<UInt8>) -> [UInt8] {
  var out: [UInt8] = []
  var i = d.startIndex
  while i < d.endIndex {
    let hi = d[i]
    let n = min(7, d.endIndex - i - 1)
    for k in 0..<max(0, n) { out.append(d[i + 1 + k] | ((hi >> UInt8(k)) & 1) << 7) }
    i += 1 + max(0, n)
  }
  return out
}

func num(_ v: UInt32, _ groups: Int) -> [UInt8] {
  (0..<groups).map { UInt8((v >> (7 * UInt32($0))) & 0x7F) }
}

func getNum(_ b: [UInt8], _ at: Int, _ groups: Int) -> UInt32 {
  var v: UInt32 = 0
  for k in 0..<groups where at + k < b.count { v |= UInt32(b[at + k] & 0x7F) << (7 * UInt32(k)) }
  return v
}

func crc32(_ data: [UInt8]) -> UInt32 {
  var c: UInt32 = 0xFFFF_FFFF
  for b in data {
    c ^= UInt32(b)
    for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
  }
  return ~c
}

/// A frame (SYSEX.md, v4): F0 7D 49 43 cmd seq body check F7, the check the
/// CRC-32 of cmd, seq and body.
func frame(_ cmd: UInt8, _ seq: UInt8, _ body: [UInt8] = []) -> [UInt8] {
  let inner = [cmd, seq & 0x7F] + body
  return [0xF0] + sysexId + inner + num(crc32(inner), 5) + [0xF7]
}

/// A frame from the pedal with its check checked and taken off (so the
/// body ends before F7, as it did before v4); nil if it came garbled.
func verified(_ m: [UInt8]) -> [UInt8]? {
  guard m.count >= 12 else { return nil }
  let at = m.count - 6
  let inner = Array(m[4..<at])
  guard getNum(m, at, 5) == crc32(inner) else { return nil }
  return [0xF0] + sysexId + inner + [0xF7]
}

// --- MIDI ------------------------------------------------------------------------

func name(_ e: MIDIEndpointRef) -> String {
  var s: Unmanaged<CFString>?
  MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s)
  return (s?.takeRetainedValue() as String?) ?? "?"
}

let args = CommandLine.arguments
guard args.count >= 2 else {
  print("usage: icapn-upload <port> [rules file | config file | clear | reboot]")
  exit(2)
}
let want = args[1].lowercased()
var client = MIDIClientRef()
MIDIClientCreate("icapn-upload" as CFString, nil, nil, &client)

var dest: MIDIEndpointRef = 0
// (Not the pedal's second port, "iCap'n Controllers", unless asked for: it answers none of this.)
func wanted(_ n: String) -> Bool { n.contains(want) && (want.contains("controllers") || !n.contains("controllers")) }
for i in 0..<MIDIGetNumberOfDestinations() where wanted(name(MIDIGetDestination(i)).lowercased()) {
  dest = MIDIGetDestination(i)
  break
}
guard dest != 0 else { print("no MIDI destination matching '\(args[1])'"); exit(1) }

// Replies: whole F0..F7 messages of ours, from any source.
var replies: [[UInt8]] = []
var partial: [UInt8] = []
let lock = NSLock()
var inPort = MIDIPortRef()
MIDIInputPortCreateWithBlock(client, "in" as CFString, &inPort) { list, _ in
  for p in list.unsafeSequence() {
    let n = Int(p.pointee.length)
    let bytes = withUnsafeBytes(of: p.pointee.data) { Array($0.prefix(n)) }
    lock.lock()
    for b in bytes {
      if b == 0xF0 { partial = [b] } else if !partial.isEmpty {
        partial.append(b)
        if b == 0xF7 {
          if partial.count >= 7 && Array(partial[1...3]) == sysexId, let f = verified(partial) { replies.append(f) }
          partial = []
        }
      }
    }
    lock.unlock()
  }
}
for i in 0..<MIDIGetNumberOfSources() { MIDIPortConnectSource(inPort, MIDIGetSource(i), nil) }
var outPort = MIDIPortRef()
MIDIOutputPortCreate(client, "out" as CFString, &outPort)

func send(_ bytes: [UInt8]) {
  let size = 1024 + bytes.count
  let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
  defer { buf.deallocate() }
  let pl = buf.bindMemory(to: MIDIPacketList.self, capacity: 1)
  let pkt = MIDIPacketListInit(pl)
  _ = MIDIPacketListAdd(pl, size, pkt, 0, bytes.count, bytes)
  MIDISend(outPort, dest, pl)
}

/// Send a frame and wait for the reply with the same seq. Sent again, as it
/// was, when no answer comes (or one comes garbled) or the pedal says it got
/// it garbled (NAK 10): the pedal answers a resent command, it doesn't redo it.
func request(_ f: [UInt8], timeout: Double = 1.0, tries: Int = 4) -> [UInt8]? {
  let seq = f[5]
  for _ in 0..<tries {
    send(f)
    let until = Date().addingTimeInterval(timeout)
    waiting: while Date() < until {
      RunLoop.current.run(until: Date().addingTimeInterval(0.005))
      lock.lock()
      if let i = replies.firstIndex(where: { $0[5] == seq }) {
        let r = replies.remove(at: i)
        lock.unlock()
        if r[4] == 0x42 && r.count > 6 && r[6] == 10 { break waiting }   // garbled on the way: again
        return r
      }
      lock.unlock()
    }
  }
  return nil
}

let errors = [1: "malformed frame", 2: "CRC mismatch", 3: "wrong offset", 4: "too large",
              5: "no upload in progress", 6: "failed validation", 7: "couldn't store",
              8: "unknown target", 9: "incomplete", 10: "garbled on the way"]

func describe(_ r: [UInt8]?) -> String {
  guard let r = r else { return "no reply" }
  let body = Array(r[6..<(r.count - 1)])
  switch r[4] {
  case 0x40: return "ACK \(getNum(body, 1, 5))"
  case 0x42: return "NAK \(errors[Int(body[0])] ?? "error \(body[0])") (\(getNum(body, 1, 5)))"
  default: return "reply \(r[4])"
  }
}

var seq = UInt8.random(in: 0...127)   // a new seq for each request (not 0 each run)
func nextSeq() -> UInt8 { seq = (seq + 1) & 0x7F; return seq }

func hello() {
  guard let r = request(frame(0x01, nextSeq())), r[4] == 0x41 else { print("no INFO reply"); exit(1) }
  let b = Array(r[6..<(r.count - 1)])
  if b[0] < 2 { print("the pedal speaks protocol \(b[0]); this tool needs 2"); exit(1) }
  let fw = String(bytes: b[25...], encoding: .ascii) ?? "?"
  print("\(fw): protocol \(b[0]), chunk \(getNum(b, 1, 2)), rules max \(getNum(b, 3, 3)), " +
        "config max \(getNum(b, 6, 3))")
  let n = getNum(b, 9, 3)
  print(n == 0 ? "no rules program stored" :
        String(format: "rules program: %d bytes, crc %08x", n, getNum(b, 12, 5)))
  print(String(format: "config: %d bytes, crc %08x", getNum(b, 17, 3), getNum(b, 20, 5)))
  if b[0] >= 15 && b.count > 79 {
    let ff = b[56]
    print(String(format: "firmware %d.%d.%d, build %08x, running slot %@%@; bootloader version %d",
                 Int(b[35]), Int(b[36]), Int(b[37]), getNum(b, 51, 5), ff & 4 != 0 ? "B" : "A",
                 ff & 2 != 0 ? " (on trial)" : "", Int(b[58])))
    print(String(format: "slot A %d KB; slot B %@; saved rigs from 0x%06x", getNum(b, 69, 5) / 1024,
                 getNum(b, 64, 5) == 0 ? "not placed" :
                   String(format: "%d KB at 0x%06x", getNum(b, 64, 5) / 1024, getNum(b, 59, 5)),
                 getNum(b, 74, 5)))
  }
}

func read(_ target: UInt8) -> [UInt8] {
  var out: [UInt8] = []
  while true {
    let r = request(frame(0x16, nextSeq(), [target] + num(UInt32(out.count), 3)))
    guard let rr = r, rr[4] == 0x43 else { print("READ @\(out.count): \(describe(r))"); exit(1) }
    let body = Array(rr[6..<(rr.count - 1)])
    let chunk = unpack7(body[6...])
    if chunk.isEmpty { return out }
    out += chunk
  }
}

func upload(_ target: UInt8, _ data: [UInt8]) {
  let t0 = Date()
  let begin = request(frame(0x10, nextSeq(), [target] + num(UInt32(data.count), 5) + num(crc32(data), 5)))
  guard let b = begin, b[4] == 0x40 else { print("BEGIN: \(describe(begin))"); exit(1) }
  var off = 0
  var frames = 0
  while off < data.count {
    let n = min(chunkBytes, data.count - off)
    let r = request(frame(0x11, nextSeq(), num(UInt32(off), 3) + pack7(data[off..<(off + n)])))
    frames += 1
    guard let rr = r else { print("DATA @\(off): no reply"); exit(1) }
    let body = Array(rr[6..<(rr.count - 1)])
    if rr[4] == 0x40 { off = Int(getNum(body, 1, 5)) }
    else if body[0] == 3 { off = Int(getNum(body, 1, 5)) }   // resume where it wants
    else { print("DATA @\(off): \(describe(r))"); exit(1) }
  }
  let c = request(frame(0x12, nextSeq()), timeout: 3.0)
  print(String(format: "%d bytes in %d frames, %.2f s: COMMIT %@", data.count, frames,
               Date().timeIntervalSince(t0), describe(c)))
  if c?[4] != 0x40 { exit(1) }
}

func readFile(_ path: String) -> [UInt8] {
  guard let d = FileManager.default.contents(atPath: path) else { print("can't read \(path)"); exit(1) }
  return [UInt8](d)
}

switch args.count > 2 ? args[2] : "info" {
case "info": hello()
case "rules": upload(1, readFile(args[3])); hello()
case "config": upload(2, readFile(args[3])); hello()
case "read":
  guard args.count > 4, let t: UInt8 = ["rules": 1, "config": 2][args[3]] else {
    print("usage: read rules|config file"); exit(2)
  }
  let data = read(t)
  FileManager.default.createFile(atPath: args[4], contents: Data(data))
  print("\(data.count) bytes -> \(args[4])")
case "send":
  let base = args[3]
  if FileManager.default.fileExists(atPath: base + ".rules") { upload(1, readFile(base + ".rules")) }
  else { print("CLEAR: \(describe(request(frame(0x14, nextSeq(), [1]), timeout: 3.0)))") }
  upload(2, readFile(base + ".cfg"))
  hello()
case "clear": print("CLEAR: \(describe(request(frame(0x14, nextSeq(), [1]), timeout: 3.0)))")
case "reboot": print("REBOOT: \(describe(request(frame(0x15, nextSeq()))))")
default: print("unknown command \(args[2])"); exit(2)
}
