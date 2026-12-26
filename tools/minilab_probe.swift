// minilab_probe: a guided ~10-minute session with an Arturia MiniLab 3 that settles what
// we've assumed about its MIDI, and writes a report to turn into settings
// (tools/MINILAB-PROBE.md).
//
//   swiftc -O tools/minilab_probe.swift -o build/minilab_probe
//   build/minilab_probe                  the session, with the MiniLab plugged in
//   build/minilab_probe --list           list the MIDI ports and exit (sends nothing)
//   build/minilab_probe --resume[=f]     carry on from a report (today's latest by default)
//   build/minilab_probe --only=daw,screen    some of it: identity, daw, arturia, user;
//                                        controls, screen, colors
//   build/minilab_probe --fake --answers=yes  all of it against a simulated MiniLab
//   build/minilab_probe --check-guard    check the send guard and exit
//
// Run it from the repo root: it writes build/minilab-probe-<date>.log (every message,
// timestamped, per port) and build/minilab-probe-<date>.json (the summary).
//
// What it sends, and to where, is fenced in (`refusal` below): only the chosen MiniLab's
// own ports, never its DIN THRU (that goes on to whatever is on the MiniLab's MIDI out),
// and only the Device Inquiry, the screen init, screen text and pad colors. Never a
// settings write (7F 42 21: it saves into a user program), a factory reset (7F 42 07),
// a settings read (7F 42 20: the same command selects a program), a template save
// (7F 42 04 other than screen text), or any channel message.
import CoreMIDI
import Foundation

// MARK: - options

let usage = """
  usage: minilab_probe [--list] [--resume[=report.json]] [--only=part,...]
         minilab_probe --fake [--answers=yes|no|y,n,p,...] [--only=part,...]
         minilab_probe --check-guard
  parts: identity, daw, arturia, user (the modes); controls, screen, colors (the sections)
  """
var fakeMode = false
var listOnly = false
var checkGuardOnly = false
var resumeFrom: String? = nil       // "" = today's latest report
var only: Set<String>? = nil
var scriptQueue: [String] = []      // --answers=y,n,...: these first, then yes
var scriptDefault: String? = nil    // set: the answers come from the script, not the keyboard
for a in CommandLine.arguments.dropFirst() {
  switch a {
  case "--fake": fakeMode = true
  case "--list": listOnly = true
  case "--check-guard": checkGuardOnly = true
  case "--resume": resumeFrom = ""
  case "-h", "--help": print(usage); exit(0)
  default:
    if a.hasPrefix("--resume=") { resumeFrom = String(a.dropFirst(9)) }
    else if a.hasPrefix("--only=") { only = Set(a.dropFirst(7).split(separator: ",").map { $0.lowercased() }) }
    else if a.hasPrefix("--answers=") {
      let v = a.dropFirst(10).lowercased()
      if v == "yes" || v == "y" { scriptDefault = "y" }
      else if v == "no" || v == "n" { scriptDefault = "n" }
      else { scriptQueue = v.split(separator: ",").map(String.init); scriptDefault = "y" }
    } else { print(usage); exit(2) }
  }
}
if scriptDefault != nil && !fakeMode {
  print("--answers is for --fake only: with a real MiniLab, the owner answers"); exit(2)
}
let modeParts = ["identity", "daw", "arturia", "user"]
let sectionParts = ["controls", "screen", "colors"]
/// A part runs unless --only names others of its kind (naming no section runs every section).
func wanted(_ part: String, _ kind: [String]) -> Bool {
  guard let o = only, !o.isDisjoint(with: kind) else { return true }
  return o.contains(part)
}

// MARK: - bytes and messages

let arturiaHeader: [UInt8] = [0xF0, 0x00, 0x20, 0x6B, 0x7F, 0x42]
let deviceInquiry: [UInt8] = [0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7]
let initValues: [UInt8] = [0x21, 0x20, 0x10]          // F0 00 20 6B 7F 42 02 02 40 6A <v> F7
let buttonIds: [UInt8] = [0x00, 0x01, 0x02, 0x03]     // Shift, Oct-, Hold, Oct+
let padIds: [UInt8] = Array(0x04...0x0B)              // pads 1-8, temporary
let pad2Ids: [UInt8] = Array(0x14...0x1B)             // pads 9-16, temporary
let persistIds: [UInt8] = Array(0x34...0x3B)          // pads 1-8, until power-off
let persist2Ids: [UInt8] = Array(0x44...0x4B)         // pads 9-16, until power-off
let colorIds = Set(buttonIds + padIds + pad2Ids + persistIds + persist2Ids)

func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02X", $0) }.joined(separator: " ") }
func hex(_ b: UInt8) -> String { String(format: "%02X", b) }

func screenInit(_ v: UInt8) -> [UInt8] { arturiaHeader + [0x02, 0x02, 0x40, 0x6A, v, 0xF7] }

/// Screen text: 04 02 60, an optional popup block, then 01 line1 00 02 line2 00.
func screenText(_ line1: String, _ line2: String, popup: [UInt8] = []) -> [UInt8] {
  func ascii(_ s: String) -> [UInt8] { Array(s.utf8.filter { $0 >= 0x20 && $0 < 0x7F }.prefix(30)) }
  var m: [UInt8] = arturiaHeader + [0x04, 0x02, 0x60]
  m += popup
  m += [0x01] + ascii(line1)
  m += [0x00, 0x02] + ascii(line2)
  return m + [0x00, 0xF7]
}
/// The gist's popup block: 1F type autohide value 00 00 (type 03 knob, 04 fader, 05 pad;
/// autohide 00 none, 02 auto).
func popupBlock(_ type: UInt8, autohide: UInt8, _ value: Int) -> [UInt8] {
  [0x1F, type, autohide, UInt8(max(0, min(127, value))), 0x00, 0x00]
}
/// The form in Arturia's Reason script (per helgobox #785): 1F 03 01 value 00.
func reasonPopupBlock(_ value: Int) -> [UInt8] { [0x1F, 0x03, 0x01, UInt8(max(0, min(127, value))), 0x00] }

func padColor(_ mode: UInt8, _ id: UInt8, _ rgb: [UInt8]) -> [UInt8] {
  arturiaHeader + [0x02, mode, 0x16, id] + rgb + [0xF7]
}
let red: [UInt8] = [0x7F, 0, 0], green: [UInt8] = [0, 0x7F, 0], blue: [UInt8] = [0, 0, 0x7F]
let white: [UInt8] = [0x7F, 0x7F, 0x7F], off: [UInt8] = [0, 0, 0], gray: [UInt8] = [0x19, 0x19, 0x19]

func dataBytes(_ status: UInt8) -> Int {
  switch status {
  case 0x80...0xBF, 0xE0...0xEF, 0xF2: return 2
  case 0xC0...0xDF, 0xF1, 0xF3: return 1
  default: return 0
  }
}

func keyOf(_ b: [UInt8]) -> String {
  let ch = Int(b[0] & 0x0F) + 1
  switch b[0] & 0xF0 {
  case 0x80, 0x90: return "note \(b.count > 1 ? Int(b[1]) : 0) ch\(ch)"
  case 0xA0: return "poly pressure \(b.count > 1 ? Int(b[1]) : 0) ch\(ch)"
  case 0xB0: return "CC \(b.count > 1 ? Int(b[1]) : 0) ch\(ch)"
  case 0xC0: return "program ch\(ch)"
  case 0xD0: return "channel pressure ch\(ch)"
  case 0xE0: return "pitch bend ch\(ch)"
  default: return b[0] == 0xF0 ? "sysex" : "system \(hex(b[0]))"
  }
}

func valueOf(_ b: [UInt8]) -> Int {
  switch b[0] & 0xF0 {
  case 0x90, 0xA0, 0xB0: return b.count > 2 ? Int(b[2]) : 0
  case 0xC0, 0xD0: return b.count > 1 ? Int(b[1]) : 0
  case 0xE0: return b.count > 2 ? Int(b[1]) | Int(b[2]) << 7 : 0
  default: return 0     // note off: velocity 0
  }
}

func describeMessage(_ b: [UInt8]) -> String {
  if b[0] == 0xF0 { return "SysEx, \(b.count) bytes" }
  let ch = Int(b[0] & 0x0F) + 1
  switch b[0] & 0xF0 {
  case 0x90 where valueOf(b) > 0: return "note on \(b[1]) vel \(b[2]) ch\(ch)"
  case 0x80, 0x90: return "note off \(b.count > 1 ? Int(b[1]) : 0) ch\(ch)"
  default: return "\(keyOf(b)) = \(valueOf(b))"
  }
}

/// Bytes from one port into whole messages (SysEx however it's split, running status).
final class Parser {
  var sysex: [UInt8]? = nil
  var running: UInt8 = 0
  var data: [UInt8] = []
  var realtime = 0      // clock, active sensing and such: counted, not kept

  func feed(_ b: UInt8, _ emit: ([UInt8]) -> Void) {
    if b >= 0xF8 { realtime += 1; return }
    if b == 0xF0 { sysex = [b]; return }
    if sysex != nil {
      if b == 0xF7 { emit(sysex! + [b]); sysex = nil; return }
      if b < 0x80 { sysex!.append(b); return }
      sysex = nil       // cut short by a status byte: dropped, the status handled below
    }
    if b >= 0x80 {
      running = b; data = []
      if dataBytes(b) == 0 { if b != 0xF7 { emit([b]) }; running = 0 }
      return
    }
    guard running != 0 else { return }
    data.append(b)
    if data.count == dataBytes(running) {
      emit([running] + data); data = []
      if running >= 0xF0 { running = 0 }
    }
  }
}

// MARK: - the log

let clockFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f }()
let isoFormat: ISO8601DateFormatter = {
  let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
}()
var logHandle: FileHandle? = nil
let logLock = NSLock()
func log(_ s: String) {
  logLock.lock(); defer { logLock.unlock() }
  logHandle?.write((clockFormat.string(from: Date()) + "  " + s + "\n").data(using: .utf8)!)
}

// MARK: - the send guard

/// Why `bytes` mustn't go to `dest`, or nil when it may.
func refusal(_ b: [UInt8], to dest: MIDIEndpointRef) -> String? {
  if !sendDests.contains(where: { $0.ref == dest }) { return "not one of the chosen MiniLab ports" }
  return formRefusal(b)
}

func formRefusal(_ b: [UInt8]) -> String? {
  func has(_ p: [UInt8]) -> Bool {
    b.count >= p.count && (0...(b.count - p.count)).contains { Array(b[$0..<($0 + p.count)]) == p }
  }
  if has([0x7F, 0x42, 0x21]) { return "a settings write (7F 42 21): it saves into the MiniLab" }
  if has([0x7F, 0x42, 0x07]) { return "a factory reset (7F 42 07)" }
  if b == deviceInquiry { return nil }
  guard b.count >= 8, Array(b[0..<6]) == arturiaHeader, b.last == 0xF7,
        b[1..<(b.count - 1)].allSatisfy({ $0 < 0x80 }) else {
    return "not one of the probe's messages (only the Device Inquiry and Arturia's screen and color SysEx)"
  }
  switch b[6] {
  case 0x02:
    if b.count == 12 && b[7] <= 2 && b[8] == 0x40 && b[9] == 0x6A && initValues.contains(b[10]) { return nil }
    if b.count == 14 && b[7] <= 2 && b[8] == 0x16 && colorIds.contains(b[9]) { return nil }
    return "an 02 message that isn't the screen init or a pad color"
  case 0x04:
    if b[7] == 0x02 && b[8] == 0x60 { return nil }
    return "a 04 message that isn't screen text (04 00 ... saves a template)"
  case 0x20: return "a settings read (7F 42 20): left out, the same command selects a program"
  default: return "command \(hex(b[6])) isn't one the probe sends"
  }
}

/// The guard against the forms it must refuse and allow; true when all hold.
func checkGuard(verbose: Bool) -> Bool {
  let cases: [(String, [UInt8], Bool)] = [
    ("Device Inquiry", deviceInquiry, true),
    ("screen init", screenInit(0x21), true),
    ("screen text with a popup", screenText("Muff Level", "64", popup: popupBlock(0x03, autohide: 0x02, 0x7F)), true),
    ("pad color", padColor(0x02, 0x04, red), true),
    ("settings write 7F 42 21", arturiaHeader + [0x21, 0x03, 0x40, 0x00, 0x00, 0x01, 0xF7], false),
    ("factory reset 7F 42 07", arturiaHeader + [0x07, 0xF7], false),
    ("factory reset with data", arturiaHeader + [0x07, 0x00, 0x00, 0xF7], false),
    ("write hidden in a color", arturiaHeader + [0x02, 0x02, 0x16, 0x04, 0x7F, 0x42, 0x21, 0xF7], false),
    ("settings read / program select 7F 42 20", arturiaHeader + [0x20, 0x03, 0x40, 0x00, 0x00, 0xF7], false),
    ("template save 04 00 20 3F", arturiaHeader + [0x04, 0x00, 0x20, 0x3F, 0x41, 0x00, 0xF7], false),
    ("02 with another parameter", arturiaHeader + [0x02, 0x02, 0x40, 0x10, 0x01, 0xF7], false),
    ("color of an unknown id", padColor(0x02, 0x60, red), false),
    ("a note on", [0x90, 0x3C, 0x64], false),
    ("someone else's SysEx", [0xF0, 0x7D, 0x49, 0x43, 0x01, 0xF7], false),
  ]
  var ok = true
  for (what, bytes, allow) in cases {
    let why = formRefusal(bytes)
    let pass = (why == nil) == allow
    ok = ok && pass
    if verbose { print("\(pass ? "ok  " : "FAIL") \(allow ? "sends  " : "refuses") \(what)\(why.map { ": \($0)" } ?? "")") }
  }
  // An allowed message to a port that wasn't chosen.
  let saved = sendDests
  sendDests = []
  let toOther = refusal(deviceInquiry, to: 12345) != nil
  sendDests = saved
  ok = ok && toOther
  if verbose { print("\(toOther ? "ok  " : "FAIL") refuses the Device Inquiry to a port that isn't the chosen MiniLab") }
  return ok
}

// MARK: - ports

struct Endpoint {
  let ref: MIDIEndpointRef
  let name: String
  let device: String
  let deviceRef: MIDIDeviceRef
  let isVirtual: Bool
  let offline: Bool
  let markedFake: Bool
  var isThru: Bool { let n = name.lowercased(); return n.contains("din") || n.contains("thru") }
}

let fakeMarker = "icaptainMinilabProbeFake" as CFString

func stringProperty(_ obj: MIDIObjectRef, _ key: CFString) -> String? {
  var s: Unmanaged<CFString>?
  guard MIDIObjectGetStringProperty(obj, key, &s) == noErr, let v = s?.takeRetainedValue() else { return nil }
  return v as String
}

func endpoint(_ ref: MIDIEndpointRef) -> Endpoint {
  var entity = MIDIEntityRef(), device = MIDIDeviceRef()
  let hasEntity = MIDIEndpointGetEntity(ref, &entity) == noErr && entity != 0
  if hasEntity { MIDIEntityGetDevice(entity, &device) }
  var offline: Int32 = 0, marked: Int32 = 0
  MIDIObjectGetIntegerProperty(ref, kMIDIPropertyOffline, &offline)
  let isMarked = MIDIObjectGetIntegerProperty(ref, fakeMarker, &marked) == noErr
  let name = stringProperty(ref, kMIDIPropertyDisplayName) ?? stringProperty(ref, kMIDIPropertyName) ?? "?"
  return Endpoint(ref: ref, name: name, device: device != 0 ? stringProperty(device, kMIDIPropertyName) ?? "?" : "",
                  deviceRef: device, isVirtual: !hasEntity, offline: offline != 0, markedFake: isMarked)
}

/// A port the real session may use: a device's port (not a virtual one), online, and not
/// the fake (by its marker or its name).
func realPort(_ e: Endpoint) -> Bool {
  !e.isVirtual && !e.offline && !e.markedFake && !e.name.lowercased().contains("fake")
}

func looksLikeMiniLab(_ s: String) -> Bool { s.lowercased().replacingOccurrences(of: " ", with: "").contains("minilab") }
func looksLikeOtherGear(_ s: String) -> Bool { let l = s.lowercased(); return l.contains("icap") || l.contains("mpk") }

var listenSources: [Endpoint] = []
var sendDests: [Endpoint] = []
var mainDest: Endpoint? = nil

// MARK: - the report

struct Answer: Codable { var id: String; var question: String; var answer: String; var note: String?; var time: String }
struct KeyStat: Codable { var key: String; var kind: String; var channel: Int?; var number: Int?; var count: Int; var values: [Int] }
struct Recording: Codable {
  var prompt: String; var time: String; var clicks: Int?; var note: String?
  var messages: Int; var keys: [KeyStat]; var sysex: [String]; var summary: String
}
struct Control: Codable {
  var message: String; var kind: String?; var channel: Int?; var number: Int?
  var encoding: String?; var encodingKind: String?; var steps: String?; var values: String?; var others: [String]?
}
struct IdentityReply: Codable {
  var sentTo: String; var attempt: Int; var from: String?; var raw: String?
  var manufacturer: String?; var family: String?; var model: String?; var version: String?
}
struct Port: Codable { var name: String; var device: String; var direction: String; var role: String }
struct ModeReport: Codable {
  var screenShows: String?
  var recordings: [String: Recording] = [:]
  var controls: [String: Control] = [:]
}
struct Report: Codable {
  var tool = "minilab_probe"
  var fake = false
  var started = ""
  var updated = ""
  var log = ""
  var ports: [Port] = []
  var screenPort: String? = nil
  var identity: [IdentityReply] = []
  var identitySummary: [String] = []
  var modes: [String: ModeReport] = [:]
  var display: [String: [String: String]] = [:]   // mode: what showed, per screen step
  var colors: [String: [String: String]] = [:]    // mode: what lit, per color step
  var answers: [Answer] = []
  var done: [String] = []
  var skipped: [String] = []
  var fakeDevice: [String: Int]? = nil
}

var report = Report()
var reportPath = ""
let reportLock = NSLock()

func save() {
  reportLock.lock(); defer { reportLock.unlock() }
  report.updated = isoFormat.string(from: Date())
  for (m, var mr) in report.modes { mr.controls = deriveControls(mr.recordings); report.modes[m] = mr }
  if let f = fake { report.fakeDevice = f.counts() }
  let enc = JSONEncoder()
  enc.outputFormatting = [.prettyPrinted, .sortedKeys]
  if let d = try? enc.encode(report) { FileManager.default.createFile(atPath: reportPath, contents: d) }
}

func lastAnswer(_ id: String) -> String? { report.answers.last { $0.id == id }?.answer }

// MARK: - MIDI

var client = MIDIClientRef()
var inPort = MIDIPortRef()
var outPort = MIDIPortRef()
var parsers: [Parser] = []
let midiLock = NSLock()
var capture: [Msg]? = nil                 // while a step records
var inbox: [Msg] = []                     // SysEx in, for the Device Inquiry
var liveHandler: ((Msg) -> Void)? = nil   // the popup echo
var echoLive = false                      // print what comes in

struct Msg { let time: Date; let port: String; let bytes: [UInt8] }

func received(_ bytes: [UInt8], from i: Int) {
  let port = i >= 0 && i < listenSources.count ? listenSources[i].name : "?"
  let m = Msg(time: Date(), port: port, bytes: bytes)
  log("IN   \(port)  \(hex(bytes))  ; \(describeMessage(bytes))")
  midiLock.lock()
  capture?.append(m)
  if bytes[0] == 0xF0 { inbox.append(m) }
  let handler = liveHandler, show = echoLive
  midiLock.unlock()
  if show { print("      <- \(describeMessage(bytes))\(bytes[0] == 0xF0 ? ": " + hex(bytes) : "")") }
  handler?(m)
}

func withPacketList(_ bytes: [UInt8], _ body: (UnsafePointer<MIDIPacketList>) -> Void) {
  let size = 1024 + bytes.count
  let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
  defer { buf.deallocate() }
  let pl = buf.bindMemory(to: MIDIPacketList.self, capacity: 1)
  let pkt = MIDIPacketListInit(pl)
  _ = MIDIPacketListAdd(pl, size, pkt, 0, bytes.count, bytes)
  body(pl)
}

/// Every send goes through here, and through the guard.
@discardableResult
func send(_ bytes: [UInt8], to dest: Endpoint?) -> Bool {
  guard let dest = dest else { return false }
  if let why = refusal(bytes, to: dest.ref) {
    log("REFUSED  \(dest.name)  \(hex(bytes))  ; \(why)")
    print("  (refused to send that: \(why))")
    return false
  }
  log("OUT  \(dest.name)  \(hex(bytes))")
  withPacketList(bytes) { MIDISend(outPort, dest.ref, $0) }
  Thread.sleep(forTimeInterval: 0.004)
  return true
}

func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }

// MARK: - the fake MiniLab (--fake)

/// Virtual ports named like a MiniLab, marked so the real session never takes them. It
/// answers the Device Inquiry with a reply whose family and model spell "Fake", logs the
/// SysEx it's sent, plays scripted controls per step, and never sends to any other port:
/// it has no output port, only its own virtual sources.
final class FakeMiniLab {
  var client = MIDIClientRef()
  var source = MIDIEndpointRef(), thruSource = MIDIEndpointRef()
  var dest = MIDIEndpointRef(), thruDest = MIDIEndpointRef()
  let lock = NSLock()
  var counted: [String: Int] = [:]
  var parsers = [Parser(), Parser()]
  var knobs = [Int](repeating: 64, count: 8)    // Arturia mode's absolute knobs
  static let identity: [UInt8] = [0xF0, 0x7E, 0x7F, 0x06, 0x02, 0x00, 0x20, 0x6B,
                                  0x46, 0x61, 0x6B, 0x65, 0x00, 0x00, 0x00, 0x00, 0xF7]   // "Fake"

  init() {
    MIDIClientCreate("minilab_probe fake MiniLab" as CFString, nil, nil, &client)
    MIDISourceCreate(client, "Minilab3 MIDI (fake)" as CFString, &source)
    MIDISourceCreate(client, "Minilab3 DIN THRU (fake)" as CFString, &thruSource)
    MIDIDestinationCreateWithBlock(client, "Minilab3 MIDI (fake)" as CFString, &dest) { [unowned self] list, _ in
      self.got(list, thru: false)
    }
    MIDIDestinationCreateWithBlock(client, "Minilab3 DIN THRU (fake)" as CFString, &thruDest) { [unowned self] list, _ in
      self.got(list, thru: true)
    }
    for e in [source, thruSource, dest, thruDest] { MIDIObjectSetIntegerProperty(e, fakeMarker, 1) }
  }

  func count(_ k: String) { lock.lock(); counted[k, default: 0] += 1; lock.unlock() }
  func counts() -> [String: Int] {
    lock.lock(); defer { lock.unlock() }
    var c = counted
    for k in ["deviceInquiry", "init", "screenText", "popup", "color", "forbidden", "dinThru", "channelMessages"] where c[k] == nil { c[k] = 0 }
    return c
  }

  func got(_ list: UnsafePointer<MIDIPacketList>, thru: Bool) {
    for p in list.unsafeSequence() {
      let n = Int(p.pointee.length)
      let bytes = withUnsafeBytes(of: p.pointee.data) { Array($0.prefix(n)) }
      for b in bytes { parsers[thru ? 1 : 0].feed(b) { self.message($0, thru: thru) } }
    }
  }

  func message(_ b: [UInt8], thru: Bool) {
    log("FAKE got\(thru ? " on DIN THRU" : "")  \(hex(b))")
    if thru { count("dinThru") }
    if formRefusal(b) != nil { count("forbidden") }
    if b[0] != 0xF0 { count("channelMessages"); return }
    if b == deviceInquiry {
      count("deviceInquiry")
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { self.emit(FakeMiniLab.identity) }
    } else if b.count > 9 && Array(b[0..<6]) == arturiaHeader {
      switch (b[6], b[8]) {
      case (0x02, 0x40): count("init")
      case (0x02, 0x16): count("color")
      case (0x04, _): count("screenText"); if b[9] == 0x1F { count("popup") }
      default: count("otherSysex")
      }
    } else { count("otherSysex") }
  }

  func emit(_ bytes: [UInt8], thru: Bool = false) {
    withPacketList(bytes) { MIDIReceived(thru ? thruSource : source, $0) }
  }

  /// What the fake sends for a step, in a mode: made-up mappings, one of each encoding.
  func play(_ step: String, mode: String) {
    let knobCCs: [UInt8] = [74, 71, 76, 77, 93, 18, 19, 16]
    func knob(_ n: Int, _ deltas: [Int]) -> [[UInt8]] {
      switch mode {
      case "daw": return deltas.map { [0xB0, knobCCs[n - 1], UInt8(64 + $0)] }                    // offset 64
      case "user": return deltas.map { [0xB1, UInt8(19 + n), UInt8($0 >= 0 ? $0 : 128 + $0)] }   // two's complement
      default: return deltas.map { d in knobs[n - 1] = max(0, min(127, knobs[n - 1] + 2 * d)); return [0xB0, knobCCs[n - 1], UInt8(knobs[n - 1])] }
      }
    }
    let padChannel: UInt8 = mode == "user" ? 0 : 9
    func pad(_ note: UInt8) -> [[UInt8]] {
      var m: [[UInt8]] = [[0x90 | padChannel, note, 100]]
      if mode == "arturia" { m.append([0xA0 | padChannel, note, 40]) }
      return m + [[0x80 | padChannel, note, 0]]
    }
    func encoder(_ d: Int) -> [[UInt8]] {
      mode == "user" ? (0..<3).map { _ in [0xB0, 114, UInt8(d > 0 ? 1 : 65)] }     // sign-magnitude
                     : (0..<3).map { _ in [0xB0, 28, UInt8(64 + d)] }
    }
    var out: [[UInt8]]
    switch step {
    case "modeSwitch": out = mode == "daw" ? [arturiaHeader + [0x02, 0x02, 0x40, 0x62, 0x01, 0xF7]] : []
    case "knob1Right": out = knob(1, [1, 1, 1, 1, 1])
    case "knob1Left": out = knob(1, [-1, -1, -1, -1, -1])
    case "knob1Fast": out = knob(1, [1, 2, 3, 5, 5, 3, 2])
    case "knob8Right": out = knob(8, [1, 1, 1])
    case "fader1": out = Array(stride(from: 0, through: 126, by: 9)).map { [0xB0, 82, UInt8($0)] } + [[0xB0, 82, 127]]
    case "pad1": out = pad(36)
    case "pad8": out = pad(43)
    case "pad9": out = pad(44)
    case "encoderRight": out = encoder(1)
    case "encoderLeft": out = encoder(-1)
    case "encoderPress": out = [[0xB0, 118, 127], [0xB0, 118, 0]]
    case "shift": out = mode == "daw" ? [[0xB0, 27, 127], [0xB0, 27, 0]] : []
    case "hold": out = [[0xB0 | padChannel, 64, 127], [0xB0 | padChannel, 64, 0]]
    case "pitchStrip": out = [8192, 10000, 12000, 10000, 8192].map { [0xE0, UInt8($0 & 0x7F), UInt8($0 >> 7)] }
    case "modStrip": out = [0, 30, 60, 90].map { [0xB0, 1, UInt8($0)] }
    case "overdraw": out = knob(1, [1, 1])
    case "echo": out = knob(1, [1, 1, 1, -1, -1])
    default: out = []      // the bank switch, Oct-, Oct+: nothing, as some will be
    }
    if step == "knob1Right" { emit([0xF8]) }     // a stray clock tick: counted, not kept
    for m in out { emit(m); pause(0.008) }
    pause(0.08)
  }
}

var fake: FakeMiniLab? = nil

// MARK: - asking the owner

enum Ask { case enter, choice, text }

func readAnswer(_ prompt: String, _ kind: Ask) -> String {
  print(prompt, terminator: " ")
  fflush(stdout)
  if let def = scriptDefault {
    var a = ""
    if kind == .choice { a = scriptQueue.isEmpty ? def : scriptQueue.removeFirst() }
    print(a.isEmpty ? "(Enter)" : a)
    return a
  }
  guard let line = readLine() else { finish("end of input") }
  return line.trimmingCharacters(in: .whitespaces)
}

let yesNo = [("y", "yes"), ("n", "no")]
let yesPartNo = [("y", "yes"), ("p", "partly: say what after the p"), ("n", "no")]

/// A question; its answer (the option's key) is kept in the report, with any note typed
/// after the key ("n the text is cut off"). nil when skipped.
@discardableResult
func ask(_ id: String, _ question: String, _ options: [(String, String)] = yesNo) -> String? {
  let keys = options.map { $0.0 }.joined(separator: "/")
  if !options.allSatisfy({ ["y", "p", "n"].contains($0.0) }) {
    for (k, text) in options { print("      \(k) = \(text)") }
  }
  while true {
    let line = readAnswer("  \(question) [\(keys), s skip, q quit]", .choice)
    if line.lowercased() == "q" { finish("quit") }
    if line.lowercased() == "s" { keep(id, question, "skipped", nil); return nil }
    var key = line.prefix(1).lowercased()
    let note = line.dropFirst().trimmingCharacters(in: .whitespaces)
    if scriptDefault != nil && !options.contains(where: { $0.0 == key }) {
      key = key == "n" ? options.last!.0 : options.first!.0     // a script's y/n onto these options
    }
    if let o = options.first(where: { $0.0 == key }) {
      keep(id, question, o.1.components(separatedBy: ":")[0], note.isEmpty ? nil : note)
      return o.0
    }
    print("  type one of \(keys) (p = partly; then a note if you like), s or q")
  }
}

func keep(_ id: String, _ question: String, _ answer: String, _ note: String?) {
  reportLock.lock()
  report.answers.append(Answer(id: id, question: question, answer: answer, note: note, time: isoFormat.string(from: Date())))
  let parts = id.split(separator: ".").map(String.init)
  if parts.count == 3 {
    let v = answer + (note.map { ": " + $0 } ?? "")
    if parts[1] == "screen" { report.display[parts[0], default: [:]][parts[2]] = v }
    if parts[1] == "colors" { report.colors[parts[0], default: [:]][parts[2]] = v }
  }
  reportLock.unlock()
  log("ANSWER  \(id)  \(answer)\(note.map { " ; " + $0 } ?? "")")
}

/// A section's banner; false when the owner skips it.
func section(_ title: String, _ text: String) -> Bool {
  print("\n=== \(title) ===")
  if !text.isEmpty { print(text) }
  let a = readAnswer("Enter to start, s to skip this, q to save and quit:", .enter).lowercased()
  if a == "q" { finish("quit") }
  log("SECTION  \(title)\(a == "s" ? " (skipped)" : "")")
  return a != "s"
}

/// Whether every step under `prefix` that ran was done (none skipped).
func complete(_ prefix: String) -> Bool { !report.skipped.contains { $0.hasPrefix(prefix + ".") } }

/// Runs a step unless it's done (a resumed report); a skipped one is offered again on resume.
func step(_ id: String, _ body: () -> Bool) {
  if report.done.contains(id) { return }
  let ok = body()
  reportLock.lock()
  if ok { report.done.append(id); report.skipped.removeAll { $0 == id } }
  else if !report.skipped.contains(id) { report.skipped.append(id) }
  reportLock.unlock()
  save()
}

// MARK: - recording controls

var currentMode = ""

/// Records what the MiniLab sends while the owner does `instruction`, until Enter.
func record(_ name: String, _ instruction: String, defaultClicks: Int? = nil, noteOnly: Bool = false) -> Recording? {
  while true {
    print("\n  > \(instruction)")
    log("STEP  \(currentMode).\(name)  \(instruction)")
    midiLock.lock(); capture = []; echoLive = true; midiLock.unlock()
    fake?.play(name, mode: currentMode)
    let line = readAnswer(noteOnly ? "    Type it, then Enter (s skip, r redo, q quit):"
                                   : "    Enter when done (a click count or a note first if you like; s skip, r redo, q quit):", .enter)
    pause(0.05)
    midiLock.lock(); let msgs = capture ?? []; capture = nil; echoLive = false; midiLock.unlock()
    switch line.lowercased() {
    case "q": finish("quit")
    case "s": return nil
    case "r": continue
    default: break
    }
    let clicks = noteOnly ? nil : Int(line) ?? defaultClicks
    let note = (noteOnly || Int(line) == nil) && !line.isEmpty ? line : nil
    let rec = makeRecording(instruction, msgs, clicks: clicks, note: note)
    print("    got: \(rec.summary)")
    return rec
  }
}

func makeRecording(_ prompt: String, _ msgs: [Msg], clicks: Int?, note: String?) -> Recording {
  var stats: [String: KeyStat] = [:]
  var order: [String] = []
  var sysex: [String] = []
  for m in msgs {
    if m.bytes[0] == 0xF0 { sysex.append(hex(m.bytes)); continue }
    let k = keyOf(m.bytes)
    if stats[k] == nil {
      let s = m.bytes[0] & 0xF0
      let kinds: [UInt8: String] = [0x80: "note", 0x90: "note", 0xA0: "polyPressure", 0xB0: "cc",
                                    0xC0: "program", 0xD0: "channelPressure", 0xE0: "pitchBend"]
      stats[k] = KeyStat(key: k, kind: kinds[s] ?? "system",
                         channel: s < 0xF0 ? Int(m.bytes[0] & 0x0F) + 1 : nil,
                         number: [0x80, 0x90, 0xA0, 0xB0].contains(s) && m.bytes.count > 1 ? Int(m.bytes[1]) : nil,
                         count: 0, values: [])
      order.append(k)
    }
    stats[k]!.count += 1
    if stats[k]!.values.count < 256 { stats[k]!.values.append(valueOf(m.bytes)) }
  }
  let keys = order.map { stats[$0]! }.sorted { $0.count > $1.count }
  var parts = keys.map { k -> String in
    let shown = k.values.prefix(12).map(String.init).joined(separator: " ")
    return "\(k.key) x\(k.count) [\(shown)\(k.values.count > 12 ? " ..." : "")]"
  }
  if !sysex.isEmpty { parts.append("SysEx x\(sysex.count)") }
  return Recording(prompt: prompt, time: isoFormat.string(from: Date()), clicks: clicks, note: note,
                   messages: msgs.count, keys: keys, sysex: sysex,
                   summary: parts.isEmpty ? "nothing (no message: the control sends nothing here, or is handled inside the MiniLab)" : parts.joined(separator: "; "))
}

// MARK: - from recordings to a control map

func relativeDelta(_ kind: String, _ v: Int) -> Int {
  switch kind {
  case "offset64": return v - 64
  case "twosComplement": return v < 64 ? v : v - 128
  case "signMagnitude": return v & 0x40 != 0 ? -(v & 0x3F) : v
  case "offset16": return v - 16
  default: return 0
  }
}

func trend(_ v: [Int], up: Bool) -> Bool {
  guard v.count >= 2, v.last != v.first else { return false }
  let against = zip(v, v.dropFirst()).filter { up ? $1 < $0 : $1 > $0 }.count
  return (up ? v.last! > v.first! : v.last! < v.first!) && against <= 1
}

/// How an encoder's values read, from a turn right (r) and a turn left (l).
func classify(right r: [Int], left l: [Int]) -> (kind: String, text: String) {
  func all(_ v: [Int], _ range: ClosedRange<Int>) -> Bool { !v.isEmpty && v.allSatisfy { range.contains($0) } }
  if r.isEmpty && l.isEmpty { return ("none", "no values") }
  if all(r, 65...96) && all(l, 32...63) { return ("offset64", "relative, offset 64 (64+n right, 64-n left)") }
  if all(r, 1...31) && all(l, 97...127) { return ("twosComplement", "relative, two's complement (n right, 128-n left)") }
  if all(r, 1...31) && all(l, 65...95) { return ("signMagnitude", "relative, sign-magnitude (n right, 64+n left)") }
  if all(r, 17...31) && all(l, 1...15) { return ("offset16", "relative, offset 16 (16+n right, 16-n left)") }
  if l.isEmpty && Set(r).count < r.count {
    if all(r, 65...96) { return ("offset64", "relative, likely offset 64 (only turned right: values repeat above 64)") }
    if all(r, 1...31) { return ("relativeLow", "relative, two's complement or sign-magnitude (only turned right; turn left to tell)") }
  }
  let up = r.isEmpty || trend(r, up: true) || r.allSatisfy { $0 == 127 }
  let down = l.isEmpty || trend(l, up: false) || l.allSatisfy { $0 == 0 }
  if up && down { return ("absolute", "absolute (the value itself, 0..127)") }
  return ("unclear", "unclear: see the values")
}

func stepsText(_ kind: String, right r: [Int], left l: [Int], fast f: [Int], clicks: Int?) -> String {
  var parts: [String] = []
  var slowMax = 0
  if kind == "absolute" {
    let diffs = zip(r, r.dropFirst()).map { $1 - $0 } + zip(l, l.dropFirst()).map { $0 - $1 }
    slowMax = diffs.map(abs).max() ?? 0
    if let a = r.first, let b = r.last { parts.append("right \(a)->\(b) in \(r.count) messages") }
    if let a = l.first, let b = l.last { parts.append("left \(a)->\(b) in \(l.count) messages") }
    parts.append("steps per message \(Set(diffs.map(abs)).sorted().map(String.init).joined(separator: ","))")
    if let c = clicks, c > 0, r.count > 1, let a = r.first, let b = r.last {
      // first to last spans count-1 steps of the count the clicks made
      let total = Double(b - a) * Double(r.count) / Double(r.count - 1)
      parts.append(String(format: "about %.1f per click (%d clicks)", total / Double(c), c))
    }
    let fd = zip(f, f.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    if !f.isEmpty { parts.append(fd > slowMax ? "fast turn steps up to \(fd) (slow \(slowMax)): accelerates" : "fast turn steps up to \(fd): no acceleration seen") }
  } else if kind != "none" && kind != "unclear" {
    let dr = r.map { relativeDelta(kind == "relativeLow" ? "twosComplement" : kind, $0) }
    let dl = l.map { relativeDelta(kind, $0) }
    slowMax = (dr + dl).map(abs).max() ?? 0
    parts.append("steps per message \(Set((dr + dl).map(abs)).sorted().map(String.init).joined(separator: ","))")
    parts.append("right +\(dr.reduce(0, +)) in \(r.count) messages" + (l.isEmpty ? "" : ", left \(dl.reduce(0, +)) in \(l.count)"))
    if let c = clicks, c > 0 { parts.append(String(format: "about %.1f per click (%d clicks)", Double(dr.reduce(0, +)) / Double(c), c)) }
    let fd = f.map { abs(relativeDelta(kind, $0)) }.max() ?? 0
    if !f.isEmpty { parts.append(fd > slowMax ? "fast turn steps up to \(fd) (slow \(slowMax)): accelerates" : "fast turn steps up to \(fd): no acceleration seen") }
  }
  return parts.joined(separator: "; ")
}

func deriveControls(_ recs: [String: Recording]) -> [String: Control] {
  var out: [String: Control] = [:]
  func top(_ id: String) -> KeyStat? { recs[id]?.keys.first }
  func base(_ ids: [String]) -> Control? {
    guard ids.contains(where: { recs[$0] != nil }) else { return nil }
    guard let k = ids.compactMap({ top($0) }).first else {
      let sx = ids.flatMap { recs[$0]?.sysex ?? [] }
      return Control(message: sx.isEmpty ? "nothing sent" : "SysEx only", others: sx.isEmpty ? nil : sx)
    }
    var c = Control(message: k.key, kind: k.kind, channel: k.channel, number: k.number)
    let others = Set(ids.flatMap { id in (recs[id]?.keys ?? []).filter { $0.key != k.key }.map(\.key) + (recs[id]?.sysex ?? []).map { "SysEx " + $0 } })
    c.others = others.isEmpty ? nil : others.sorted()
    return c
  }
  func values(_ id: String, _ key: String) -> [Int] { recs[id]?.keys.first { $0.key == key }?.values ?? [] }

  func encoder(_ name: String, _ right: String, _ left: String?, _ fast: String?) {
    guard var c = base([right] + [left, fast].compactMap { $0 }) else { return }
    if c.kind == "cc" {
      let r = values(right, c.message), l = left.map { values($0, c.message) } ?? []
      let (kind, text) = classify(right: r, left: l)
      c.encodingKind = kind
      c.encoding = text
      c.steps = stepsText(kind, right: r, left: l, fast: fast.map { values($0, c.message) } ?? [], clicks: recs[right]?.clicks)
    }
    out[name] = c
  }
  encoder("knob1", "knob1Right", "knob1Left", "knob1Fast")
  encoder("knob8", "knob8Right", nil, nil)
  encoder("encoder", "encoderRight", "encoderLeft", nil)

  for (name, ids) in [("fader1", ["fader1"]), ("pad1", ["pad1"]), ("pad8", ["pad8"]), ("padBank", ["padBank", "padBankBack"]),
                      ("pad9", ["pad9"]), ("encoderPress", ["encoderPress"]), ("shift", ["shift"]), ("hold", ["hold"]),
                      ("octMinus", ["octMinus"]), ("octPlus", ["octPlus"]), ("pitchStrip", ["pitchStrip"]), ("modStrip", ["modStrip"]),
                      ("modeSwitch", ["modeSwitch"])] {
    guard var c = base(ids) else { continue }
    let v = ids.flatMap { values($0, c.message) }
    if !v.isEmpty {
      if name == "fader1" || name.hasSuffix("Strip") {
        c.values = "\(v.min()!)..\(v.max()!) in \(v.count) messages"
        c.encoding = trend(v, up: true) || name.hasSuffix("Strip") ? "absolute" : "unclear: see the values"
      } else if c.kind == "note" {
        let on = v.filter { $0 > 0 }
        c.values = "note on vel \(Set(on).sorted().map(String.init).joined(separator: ","))" + (v.contains(0) ? ", then note off" : ", no note off")
      } else {
        c.values = v.prefix(16).map(String.init).joined(separator: ",")
      }
    }
    out[name] = c
  }
  return out
}

// MARK: - finishing

var colorBytesTouched: Set<UInt8> = []
var finishing = false

func restoreGray() {
  guard !colorBytesTouched.isEmpty, let d = mainDest else { return }
  print("\n  Restoring the pads and buttons to gray ...")
  for m in colorBytesTouched.sorted() {
    for id in colorIds.sorted() { send(padColor(m, id, gray), to: d) }
  }
  colorBytesTouched = []
}

func finish(_ why: String) -> Never {
  if finishing { exit(0) }
  finishing = true
  liveHandler = nil
  restoreGray()
  log("END  \(why)")
  save()
  printSummary()
  print("\nReport: \(reportPath)\nLog:    \(report.log)")
  if let f = fake {
    let c = f.counts()
    let bad = (c["forbidden"] ?? 0) + (c["dinThru"] ?? 0) + (c["channelMessages"] ?? 0)
    print("Fake MiniLab got: " + c.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    if bad > 0 { print("FAIL: the fake was sent something the probe must never send"); exit(1) }
  }
  exit(0)
}

func printSummary() {
  print("\n=== Summary ===")
  for s in report.identitySummary { print("Identity: \(s)") }
  for m in ["daw", "arturia", "user"] {
    guard let mr = report.modes[m] else { continue }
    print("\n\(m) mode (screen showed: \(mr.screenShows ?? "?"))")
    let order = ["modeSwitch", "knob1", "knob8", "fader1", "pad1", "pad8", "padBank", "pad9", "encoder", "encoderPress",
                 "shift", "hold", "octMinus", "octPlus", "pitchStrip", "modStrip"]
    for (name, c) in mr.controls.sorted(by: { (order.firstIndex(of: $0.key) ?? 99) < (order.firstIndex(of: $1.key) ?? 99) }) {
      let rest = [c.encoding, c.steps, c.values].compactMap { $0 }.joined(separator: "; ")
      print("  \(name): \(c.message)\(rest.isEmpty ? "" : " - " + rest)")
    }
    for (k, v) in (report.display[m] ?? [:]).sorted(by: { $0.key < $1.key }) { print("  screen \(k): \(v)") }
    for (k, v) in (report.colors[m] ?? [:]).sorted(by: { $0.key < $1.key }) { print("  colors \(k): \(v)") }
  }
  if !report.skipped.isEmpty { print("\nSkipped (offered again with --resume): \(report.skipped.joined(separator: ", "))") }
}

// MARK: - 1. Device Inquiry

func parseIdentity(_ b: [UInt8]) -> (String, String, String, String)? {
  guard b.count >= 15, b[1] == 0x7E, b[3] == 0x06, b[4] == 0x02 else { return nil }
  let three = b[5] == 0x00
  let man = three ? Array(b[5...7]) : [b[5]]
  let at = three ? 8 : 6
  guard b.count >= at + 9 else { return (hex(man), "?", "?", "?") }
  let manName = man == [0x00, 0x20, 0x6B] ? " (Arturia)" : ""
  let fam = Array(b[at..<(at + 2)]), model = Array(b[(at + 2)..<(at + 4)]), ver = Array(b[(at + 4)..<(at + 8)])
  let spelled = String(bytes: fam + model, encoding: .ascii) == "Fake" ? " (FAKE: the --fake MiniLab)" : ""
  return (hex(man) + manName + spelled, hex(fam) + " (\(Int(fam[0]) | Int(fam[1]) << 7))",
          hex(model) + " (\(Int(model[0]) | Int(model[1]) << 7))", ver.map { String($0) }.joined(separator: "."))
}

func identitySection() {
  guard wanted("identity", modeParts) else { return }
  step("identity") {
    guard section("1. Device Inquiry", "Asks each MiniLab port who it is, three times, a moment apart. Nothing to do but watch.") else { return false }
    report.identity = []
    report.identitySummary = []
    for d in sendDests {
      var answered = 0
      var froms: Set<String> = []
      var last: (String, String, String, String)? = nil
      for attempt in 1...3 {
        midiLock.lock(); inbox = []; midiLock.unlock()
        send(deviceInquiry, to: d)
        pause(0.8)
        midiLock.lock(); let replies = inbox.filter { $0.bytes.count > 4 && $0.bytes[1] == 0x7E && $0.bytes[3] == 0x06 && $0.bytes[4] == 0x02 }; midiLock.unlock()
        if replies.isEmpty { report.identity.append(IdentityReply(sentTo: d.name, attempt: attempt)) }
        for r in replies {
          let p = parseIdentity(r.bytes)
          last = p ?? last
          froms.insert(r.port)
          report.identity.append(IdentityReply(sentTo: d.name, attempt: attempt, from: r.port, raw: hex(r.bytes),
                                               manufacturer: p?.0, family: p?.1, model: p?.2, version: p?.3))
        }
        if !replies.isEmpty { answered += 1 }
        print("  \(d.name), try \(attempt): \(replies.isEmpty ? "no answer" : replies.map { hex($0.bytes) + " (from " + $0.port + ")" }.joined(separator: "; "))")
        pause(0.4)
      }
      let s = "\(d.name): answered \(answered) of 3" + (froms.isEmpty ? "" : " from \(froms.sorted().joined(separator: ", "))") +
        (last.map { ", manufacturer \($0.0), family \($0.1), model \($0.2), version \($0.3)" } ?? "")
      report.identitySummary.append(s)
      print("  => \(s)")
    }
    return true
  }
}

// MARK: - 2. controls

struct ModeInfo { let id: String; let label: String; let how: String }
let modes = [
  ModeInfo(id: "daw", label: "DAW", how: "Press Shift + pad 3 until the screen shows the DAW mode."),
  ModeInfo(id: "arturia", label: "Arturia", how: "Press Shift + pad 3 until the screen shows the Arturia mode."),
  ModeInfo(id: "user", label: "User program", how: "Press Shift + pad 3 until the screen shows a user program (any one)."),
]

let controlSteps: [(String, String, Int?)] = [
  ("knob1Right", "Turn knob 1 slowly RIGHT, 5 clicks, counting them (no clicks? a quarter turn, and type 0).", 5),
  ("knob1Left", "Turn knob 1 slowly LEFT, 5 clicks (or a quarter turn, and type 0).", 5),
  ("knob1Fast", "Turn knob 1 FAST to the right, about half a turn.", nil),
  ("knob8Right", "Turn knob 8 slowly right, 3 clicks.", 3),
  ("fader1", "Move fader 1 from the bottom all the way to the top.", nil),
  ("pad1", "Press and release pad 1 (the first pad).", nil),
  ("pad8", "Press and release pad 8.", nil),
  ("padBank", "Switch the pads to their second bank (pads 9-16), however the MiniLab does it; type how (or 'none' if there's no way).", nil),
  ("pad9", "Press and release the first pad (pad 9 in that bank; just press pad 1 if there was no bank switch).", nil),
  ("padBankBack", "Switch the pads back to the first bank.", nil),
  ("encoderRight", "Turn the main (clickable) encoder RIGHT 3 clicks. (If a menu opens, leave it without changing anything.)", 3),
  ("encoderLeft", "Turn the main encoder LEFT 3 clicks.", 3),
  ("encoderPress", "Press the main encoder once. (If it opens or selects something, back out without changing anything.)", nil),
  ("shift", "Press and release Shift, on its own.", nil),
  ("hold", "Press and release Hold.", nil),
  ("octMinus", "Press and release Oct-.", nil),
  ("octPlus", "Press and release Oct+ (back where it was).", nil),
  ("pitchStrip", "Optional: slide a finger up the pitch strip and let go (s to skip).", nil),
  ("modStrip", "Optional: slide a finger along the mod strip (s to skip).", nil),
]

func controlsSection(_ m: ModeInfo) {
  guard wanted("controls", sectionParts) else { return }
  step("\(m.id).controls") {
    guard section("2. \(m.label) mode: controls", "Do each thing, then press Enter. What arrives is printed as it comes.") else { return false }
    for (name, instruction, clicks) in controlSteps {
      step("\(m.id).controls.\(name)") {
        guard let rec = record(name, instruction, defaultClicks: clicks) else { return false }
        reportLock.lock(); report.modes[m.id, default: ModeReport()].recordings[name] = rec; reportLock.unlock()
        return true
      }
    }
    save()
    if let c = report.modes[m.id]?.controls["knob1"] {
      print("  knob 1: \(c.message), \(c.encoding ?? "?")\(c.steps.map { "; " + $0 } ?? "")")
    }
    return complete("\(m.id).controls")
  }
}

// MARK: - 3. the screen

func screenSection(_ m: ModeInfo) {
  guard wanted("screen", sectionParts) else { return }
  step("\(m.id).screen") {
    guard section("3. \(m.label) mode: the screen", "The probe writes to the MiniLab's screen; say what shows.") else { return false }
    var dest = sendDests.first { $0.name == report.screenPort } ?? mainDest
    let id = { (s: String) in "\(m.id).screen.\(s)" }

    step(id("textNoInit")) {
      send(screenText("iCap'n probe", "no init"), to: dest)
      return ask(id("textNoInit"), "Does the screen show 'iCap'n probe' / 'no init'?", yesPartNo) != nil
    }
    for v in initValues {
      if initValues.contains(where: { lastAnswer(id("init" + hex($0))) == "yes" }) { break }
      step(id("init" + hex(v))) {
        send(screenInit(v), to: dest); pause(0.03)
        send(screenText("iCap'n probe", "init \(hex(v))"), to: dest)
        return ask(id("init" + hex(v)), "Does the screen show 'iCap'n probe' / 'init \(hex(v))'?", yesPartNo) != nil
      }
    }
    let worked = initValues.first { lastAnswer(id("init" + hex($0))) == "yes" }
    let anyText = worked != nil || lastAnswer(id("textNoInit")) == "yes"
    if !anyText && sendDests.count > 1 {
      step(id("otherPorts")) {
        print("  Trying the MiniLab's other ports, each with its number:")
        for (i, d) in sendDests.enumerated() {
          send(screenInit(0x21), to: d); pause(0.03)
          send(screenText("iCap'n probe", "port \(i + 1)"), to: d); pause(0.3)
          print("    port \(i + 1): \(d.name)")
        }
        let a = readAnswer("  Which port number shows on the screen (Enter if none)?", .text)
        keep(id("otherPorts"), "Which port's text showed?", a.isEmpty ? "none" : a, nil)
        if let n = Int(a), n >= 1, n <= sendDests.count { dest = sendDests[n - 1]; report.screenPort = dest?.name }
        return true
      }
    }
    let initByte = worked ?? 0x21
    func show(_ l1: String, _ l2: String, _ popup: [UInt8]) {
      send(screenInit(initByte), to: dest); pause(0.03)
      send(screenText(l1, l2, popup: popup), to: dest)
    }
    step(id("knobPopup")) {
      show("Muff Level", "64", popupBlock(0x03, autohide: 0x02, 64))
      guard ask(id("knobPopup"), "A knob popup: 'Muff Level' / '64', a knob or bar at about half?", yesPartNo) != nil else { return false }
      return ask(id("knobPopupHides"), "Did it go away by itself within a few seconds?") != nil
    }
    step(id("faderPopup")) {
      show("Fader test", "100", popupBlock(0x04, autohide: 0x02, 100))
      return ask(id("faderPopup"), "A fader popup: 'Fader test' / '100', a fader or bar near the top?", yesPartNo) != nil
    }
    step(id("padPopup")) {
      show("Pad test", "32", popupBlock(0x05, autohide: 0x02, 32))
      return ask(id("padPopup"), "A pad popup: 'Pad test' / '32'?", yesPartNo) != nil
    }
    step(id("noAutohide")) {
      show("Stays up", "127", popupBlock(0x03, autohide: 0x00, 127))
      print("  (wait about 3 seconds)")
      return ask(id("noAutohide"), "A knob popup at full, 'Stays up' / '127', still showing after 3 seconds?", yesPartNo) != nil
    }
    step(id("reasonPopup")) {
      show("Reason form", "64", reasonPopupBlock(64))
      return ask(id("reasonPopup"), "A popup: 'Reason form' / '64'? (the other popup block, 1F 03 01 VV 00)", yesPartNo) != nil
    }
    let popupForm: (Int) -> [UInt8] = lastAnswer(id("knobPopup")) != "yes" && lastAnswer(id("reasonPopup")) == "yes"
      ? { reasonPopupBlock($0) } : { popupBlock(0x03, autohide: 0x02, $0) }

    step(id("overdraw")) {
      show("Muff Level", "64", popupForm(64))
      guard let rec = record("overdraw", "Right after our 'Muff Level' popup: turn knob 1 right two clicks and watch the screen.") else { return false }
      reportLock.lock(); report.modes[m.id, default: ModeReport()].recordings["overdraw"] = rec; reportLock.unlock()
      return ask(id("overdraw"), "What did the screen do?",
                 [("o", "the MiniLab drew its own popup (e.g. 'Knob 1') over ours"), ("f", "flashed between ours and its own"),
                  ("k", "kept ours"), ("x", "something else: say what after the x")]) != nil
    }
    step(id("echo")) {
      let knob = report.modes[m.id]?.controls["knob1"]
      let knobKey = knob?.kind == "cc" ? knob?.message : nil
      let kind = knob?.encodingKind ?? "absolute"
      var value = 64
      var answered = 0
      let echoLock = NSLock()
      midiLock.lock()
      liveHandler = { msg in
        guard msg.bytes.count == 3, msg.bytes[0] & 0xF0 == 0xB0, knobKey == nil || keyOf(msg.bytes) == knobKey else { return }
        echoLock.lock()
        value = kind == "absolute" || kind == "unclear" || kind == "none" ? Int(msg.bytes[2])
              : max(0, min(127, value + relativeDelta(kind == "relativeLow" ? "twosComplement" : kind, Int(msg.bytes[2]))))
        let v = value
        answered += 1
        echoLock.unlock()
        send(screenText("Echo", "\(v)", popup: popupForm(v)), to: dest)
      }
      midiLock.unlock()
      print("  The probe now answers each turn of knob 1 (\(knobKey ?? "any CC")) with its own popup of the value.")
      let rec = record("echo", "Turn knob 1 back and forth for a few seconds, slowly then fast, watching the screen.")
      midiLock.lock(); liveHandler = nil; midiLock.unlock()
      guard let rec = rec else { return false }
      reportLock.lock(); report.modes[m.id, default: ModeReport()].recordings["echo"] = rec; reportLock.unlock()
      print("    answered \(answered) turns with a popup")
      keep(id("echoSent"), "Popups the probe sent in answer", "\(answered)", nil)
      guard ask(id("echoFollows"), "Did our 'Echo' popup follow the knob, with the right value?", yesPartNo) != nil else { return false }
      return ask(id("echoFlicker"), "Did it flicker (the MiniLab's own popup and ours fighting)?", yesPartNo) != nil
    }
    return complete("\(m.id).screen")
  }
}

// MARK: - 4. colors

func colorsSection(_ m: ModeInfo, modeBytes: [UInt8]) {
  guard wanted("colors", sectionParts) else { return }
  step("\(m.id).colors") {
    guard section("4. \(m.label) mode: pad and button colors",
                  "The probe lights pads and buttons; say what lit. They go back to gray at the end.") else { return false }
    let dest = mainDest
    let id = { (s: String) in "\(m.id).colors.\(s)" }
    let rgbw = [red, green, blue, white]
    func clearAll() {
      for b in modeBytes { colorBytesTouched.insert(b); for i in colorIds.sorted() { send(padColor(b, i, off), to: dest) } }
      pause(0.1)
    }
    func paint(_ b: UInt8, _ ids: [UInt8], _ colors: [[UInt8]]) {
      colorBytesTouched.insert(b)
      for (k, i) in ids.enumerated() { send(padColor(b, i, colors[k % colors.count]), to: dest) }
    }
    var surviveChecked = report.done.contains(id("pressSurvives"))
    for b in modeBytes {
      let mb = "mode" + hex(b)
      step(id(mb + "Temp")) {
        clearAll()
        paint(b, padIds, rgbw)
        paint(b, buttonIds, rgbw)
        print("  (sent: color messages with mode byte \(hex(b)), temporary ids: pads 04..0B, buttons 00..03)")
        guard ask(id(mb + "TempPads"), "Pads 1-8: red, green, blue, white, red, green, blue, white (left to right)?", yesPartNo) != nil else { return false }
        return ask(id(mb + "TempButtons"), "Buttons Shift, Oct-, Hold, Oct+: red, green, blue, white?", yesPartNo) != nil
      }
      if !surviveChecked && lastAnswer(id(mb + "TempPads")) == "yes" {
        surviveChecked = true
        step(id("pressSurvives")) {
          ask(id("pressSurvives"), "Press and release pad 1. Is it red again afterwards?", yesPartNo) != nil
        }
        step(id("bankSurvives")) {
          ask(id("bankSurvives"), "Switch the pad bank and back. Are pads 1-8 still red, green, blue, white, ...?", yesPartNo) != nil
        }
        step(id(mb + "TempBank2")) {
          paint(b, pad2Ids, [white, blue, green, red])
          return ask(id(mb + "TempBank2"), "Switch to the second bank (pads 9-16): white, blue, green, red, white, ...? (then switch back)", yesPartNo) != nil
        }
      }
      step(id(mb + "Persist")) {
        clearAll()
        paint(b, persistIds, [blue])
        paint(b, persist2Ids, [green])
        print("  (sent: mode byte \(hex(b)), persistent ids: pads 34..3B blue, 44..4B green)")
        guard ask(id(mb + "PersistPads"), "Pads 1-8 all blue?", yesPartNo) != nil else { return false }
        return ask(id(mb + "PersistBank2"), "Switch to the second bank: pads 9-16 all green? (then switch back)", yesPartNo) != nil
      }
      if lastAnswer(id(mb + "PersistPads")) == "yes" && !report.done.contains(where: { $0.hasPrefix(id("layers")) }) {
        step(id("layers" + hex(b))) {
          paint(b, [padIds[0]], [red])
          guard ask(id("layers" + hex(b) + "Temp"), "Now pad 1 red (a temporary color over the persistent blue), the others still blue?", yesPartNo) != nil else { return false }
          return ask(id("layers" + hex(b) + "Press"), "Press and release pad 1. What color is it afterwards?",
                     [("r", "red"), ("b", "blue"), ("x", "something else: say what")]) != nil
        }
      }
    }
    restoreGray()
    return complete("\(m.id).colors")
  }
}

// MARK: - the session

func openReport() {
  let dir = FileManager.default.currentDirectoryPath + "/build"
  try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
  let day: String = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }()
  let base = "\(dir)/minilab-probe\(fakeMode ? "-fake" : "")-\(day)"
  func path(_ n: Int) -> String { n == 1 ? base : "\(base)-\(n)" }
  var n = 1
  while FileManager.default.fileExists(atPath: path(n) + ".json") { n += 1 }
  if let r = resumeFrom {
    let p = r.isEmpty ? (n > 1 ? path(n - 1) + ".json" : "") : r
    guard !p.isEmpty, let d = FileManager.default.contents(atPath: p), let old = try? JSONDecoder().decode(Report.self, from: d) else {
      print("nothing to resume\(p.isEmpty ? " from today" : " in \(p)")"); exit(1)
    }
    if old.fake != fakeMode { print("\(p) is from a \(old.fake ? "--fake" : "real") run"); exit(1) }
    report = old
    reportPath = p
    print("Resuming \(p): \(old.done.count) steps done, \(old.skipped.count) skipped")
  } else {
    reportPath = path(n) + ".json"
    report.started = isoFormat.string(from: Date())
    report.log = path(n) + ".log"
  }
  report.fake = fakeMode
  if !FileManager.default.fileExists(atPath: report.log) { FileManager.default.createFile(atPath: report.log, contents: nil) }
  logHandle = FileHandle(forWritingAtPath: report.log)
  logHandle?.seekToEndOfFile()
}

func printPorts(_ srcs: [Endpoint], _ dsts: [Endpoint]) {
  print("MIDI ports:")
  for (dir, list) in [("in ", srcs), ("out", dsts)] {
    for e in list {
      let flags = [e.isVirtual ? "virtual" : nil, e.offline ? "offline" : nil, e.markedFake ? "the probe's fake" : nil,
                   looksLikeMiniLab(e.name + " " + e.device) && realPort(e) ? "MiniLab?" : nil].compactMap { $0 }
      print("  \(dir)  \(e.name)\(e.device.isEmpty ? "" : "  [device: \(e.device)]")\(flags.isEmpty ? "" : "  (" + flags.joined(separator: ", ") + ")")")
    }
  }
}

/// The MiniLab's ports: the fake's in --fake; otherwise a real device the owner confirms.
func choosePorts() -> (sources: [Endpoint], dests: [Endpoint]) {
  if let f = fake {
    return ([f.source, f.thruSource].map(endpoint), [f.dest, f.thruDest].map(endpoint))
  }
  let srcs = (0..<MIDIGetNumberOfSources()).map { endpoint(MIDIGetSource($0)) }
  let dsts = (0..<MIDIGetNumberOfDestinations()).map { endpoint(MIDIGetDestination($0)) }
  printPorts(srcs, dsts)
  if listOnly { exit(0) }
  let real = (srcs + dsts).filter(realPort)
  var devices: [(MIDIDeviceRef, String)] = []
  for e in real where !devices.contains(where: { $0.0 == e.deviceRef }) { devices.append((e.deviceRef, e.device)) }
  guard !devices.isEmpty else { print("\nNo MIDI device is connected. Plug the MiniLab in and run it again."); exit(1) }
  let minis = devices.filter { d in looksLikeMiniLab(d.1) || real.contains { $0.deviceRef == d.0 && looksLikeMiniLab($0.name) } }
  var chosen: MIDIDeviceRef? = nil
  if minis.count == 1 {
    let a = readAnswer("\nUse the ports of '\(minis[0].1)'? [Y/n]", .text).lowercased()
    if a.isEmpty || a.hasPrefix("y") { chosen = minis[0].0 }
  }
  while chosen == nil {
    print("\nDevices:")
    for (i, d) in devices.enumerated() { print("  \(i + 1). \(d.1): " + real.filter { $0.deviceRef == d.0 }.map(\.name).joined(separator: ", ")) }
    let a = readAnswer("Which is the MiniLab (a number, q to quit)?", .text)
    if a.lowercased() == "q" { exit(0) }
    guard let n = Int(a), n >= 1, n <= devices.count else { continue }
    let d = devices[n - 1]
    if looksLikeOtherGear(d.1) { print("That's not a MiniLab: the probe won't talk to it."); continue }
    if !looksLikeMiniLab(d.1) && readAnswer("'\(d.1)' doesn't look like a MiniLab. Type yes to use it anyway:", .text) != "yes" { continue }
    chosen = d.0
  }
  let mine = { (e: Endpoint) in realPort(e) && e.deviceRef == chosen! && !looksLikeOtherGear(e.name) }
  return (srcs.filter(mine), dsts.filter(mine))
}

// --- the run ---

if checkGuardOnly { exit(checkGuard(verbose: true) ? 0 : 1) }
guard checkGuard(verbose: false) else { print("the send guard failed its check: run --check-guard"); exit(1) }

MIDIClientCreate("minilab_probe" as CFString, nil, nil, &client)
if fakeMode { fake = FakeMiniLab() }
let (chosenSources, chosenDests) = choosePorts()
listenSources = chosenSources
sendDests = chosenDests.filter { !$0.isThru }
guard !sendDests.isEmpty else { print("The MiniLab has no port the probe can send to."); exit(1) }
mainDest = sendDests.first { let n = $0.name.lowercased(); return n.contains("midi") && !["mcu", "hui", "alv"].contains { n.contains($0) } } ?? sendDests[0]

openReport()
report.ports = chosenSources.map { Port(name: $0.name, device: $0.device, direction: "in", role: "listened") } +
  chosenDests.map { Port(name: $0.name, device: $0.device, direction: "out",
                         role: $0.isThru ? "not sent to (DIN THRU passes on to the MIDI out)" : $0.ref == mainDest!.ref ? "sent to (main)" : "sent to (Device Inquiry)") }
log("START  \(fakeMode ? "fake " : "")session; listening to \(chosenSources.map(\.name)); sending to \(sendDests.map(\.name)), main \(mainDest!.name)")
print("\nListening to: \(chosenSources.map(\.name).joined(separator: ", "))")
print("Sending to:   \(sendDests.map(\.name).joined(separator: ", ")) (main: \(mainDest!.name))")
if chosenDests.contains(where: { $0.isThru }) { print("Not sending to: \(chosenDests.filter(\.isThru).map(\.name).joined(separator: ", ")) (it goes on to the MIDI out)") }

parsers = listenSources.map { _ in Parser() }
MIDIInputPortCreateWithBlock(client, "in" as CFString, &inPort) { list, refCon in
  let i = Int(bitPattern: refCon) - 1
  guard i >= 0 && i < parsers.count else { return }
  for p in list.unsafeSequence() {
    let n = Int(p.pointee.length)
    let bytes = withUnsafeBytes(of: p.pointee.data) { Array($0.prefix(n)) }
    for b in bytes { parsers[i].feed(b) { received($0, from: i) } }
  }
}
for (i, s) in listenSources.enumerated() { MIDIPortConnectSource(inPort, s.ref, UnsafeMutableRawPointer(bitPattern: i + 1)) }
MIDIOutputPortCreate(client, "out" as CFString, &outPort)

signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
interrupt.setEventHandler { print(""); finish("interrupted") }
interrupt.resume()

print("""

  About 10 minutes. At every prompt: s skips, q saves and quits (--resume carries on later),
  and anything typed after an answer is kept as a note ("n the text was cut off").
  """)
pause(0.3)
identitySection()
for m in modes where wanted(m.id, modeParts) {
  if report.done.contains(m.id) { continue }
  step(m.id) {
    guard section("\(m.label) mode", m.how) else { return false }
    currentMode = m.id
    let rec = record("modeSwitch", "\(m.how) Then type what the screen shows (Enter = '\(m.label)').", noteOnly: true)
    reportLock.lock()
    if let rec = rec {
      report.modes[m.id, default: ModeReport()].recordings["modeSwitch"] = rec
      report.modes[m.id]!.screenShows = rec.note ?? m.label
    }
    reportLock.unlock()
    controlsSection(m)
    if m.id != "user" {
      screenSection(m)
      colorsSection(m, modeBytes: m.id == "daw" ? [0x02, 0x01, 0x00] : [0x01, 0x02])
    }
    let sections = m.id == "user" ? ["controls"] : sectionParts
    return complete(m.id) && sections.allSatisfy { report.done.contains("\(m.id).\($0)") }
  }
}
finish("done")
