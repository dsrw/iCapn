// What the bridge passes for each piece of gear (TUNER.md, "The bridge"): a mode a
// device (None, SysEx, All), the rig's controllers as the pedal says them (CONTROLLERS,
// SYSEX.md), and which device is which of them, by the editor's rule
// (web/editor/app/main/pedal_connect.nim, `thru_by_default`). Plain Swift, no CoreMIDI.

import Foundation

/// What the bridge passes between a device and the pedal's Controllers port.
public enum BridgeMode: String, CaseIterable, Equatable {
  /// Nothing: the host carries it.
  case none
  /// SysEx, both ways (Cubasis drops it).
  case sysEx = "sysex"
  /// Every message, both ways: for a device the host routes nothing of.
  case all

  /// Its name on the plugin's window.
  public var title: String {
    switch self {
    case .none: return "None"
    case .sysEx: return "SysEx"
    case .all: return "All"
    }
  }
}

/// One of the rig's controllers, as CONTROLLERS says it: its dialect and the gear's name.
public struct RigController: Equatable {
  public static let akai: UInt8 = 0
  public static let miniLab3: UInt8 = 1

  public var dialect: UInt8
  public var name: String

  public init(dialect: UInt8, name: String) {
    self.dialect = dialect; self.name = name
  }
}

/// A piece of gear the bridge may pass to and from the pedal: a CoreMIDI device (all its ports),
/// not the pedal.
public struct BridgeDevice: Equatable {
  public var id: EndpointID
  public var name: String
  /// Its sources and destinations.
  public var ports: [BridgeEndpoint]
  /// The rig's controller it is (nil: none, or the pedal hasn't said).
  public var rigController: RigController?
  public var mode: BridgeMode
  /// Its mode's kept (picked, or its first once the pedal said which are the rig's); else it's
  /// None till then.
  public var chosen: Bool

  public var inRig: Bool { rigController != nil }
}

public enum RigMatch {
  /// Its letters and digits only, lowercase: "Minilab3 MIDI" is "minilab3midi".
  public static func squash(_ s: String) -> String {
    var out = ""
    for u in s.unicodeScalars {
      switch u.value {
      case 0x41...0x5A: out.unicodeScalars.append(Unicode.Scalar(u.value + 0x20)!)
      case 0x61...0x7A, 0x30...0x39: out.unicodeScalars.append(u)
      default: break
      }
    }
    return out
  }

  /// A port that goes on elsewhere (a DIN THRU) or is a DAW's (MCU/HUI, Arturia's ALV): never a controller's.
  static let elsewhere = ["thru", "mcu", "hui", "alv", "din"]

  /// Whether a port is one of the rig's controllers: its squashed name holds the gear's (3 or more
  /// characters), or "minilab3" for a MiniLab 3; never a port that goes on elsewhere.
  public static func matches(port: String, _ c: RigController) -> Bool {
    let n = squash(port)
    if n.isEmpty || elsewhere.contains(where: { n.contains($0) }) { return false }
    let w = squash(c.name)
    if w.count >= 3 && n.contains(w) { return true }
    return c.dialect == RigController.miniLab3 && n.contains("minilab3")
  }

  /// The rig's controller a port is, if any (the first that matches).
  public static func controller(port: String, in rig: [RigController]) -> RigController? {
    rig.first { matches(port: port, $0) }
  }

  /// The default for a device: SysEx for the rig's, None for the rest.
  public static func defaultMode(inRig: Bool) -> BridgeMode { inRig ? .sysEx : .none }
}

extension PedalSysEx {
  /// CONTROLLERS, asked (no body). SYSEX.md had no number for it when this was written: 2A is DO,
  /// so it takes the next free, 2F; it must be the firmware's (`CMD_CONTROLLERS`, sysex/codec.nim).
  public static let cmdControllers: UInt8 = 0x2F
  /// CONTROLLERS, the answer: how many, then each controller's dialect and name (a length, ASCII).
  public static let cmdControllersAnswer: UInt8 = 0x49
  /// The seq the plugin asks with (an editor connected at the same time matches answers by seq:
  /// one it's unlikely to be waiting on).
  public static let controllersSeq: UInt8 = 0x7E

  public static func controllersQuery(seq: UInt8 = controllersSeq) -> [UInt8] {
    frame(cmd: cmdControllers, seq: seq)
  }

  /// What a CONTROLLERS answer's body says; nil if it doesn't read as one. "How many" is a byte
  /// or, as RIG_LIST's is, `num2`: whichever reads the body exactly to its end.
  public static func parseControllers(_ body: [UInt8]) -> [RigController]? {
    func read(countBytes: Int) -> [RigController]? {
      guard body.count >= countBytes else { return nil }
      var n = 0
      for k in 0..<countBytes { n |= Int(body[k] & 0x7F) << (7 * k) }
      var at = countBytes, out: [RigController] = []
      for _ in 0..<n {
        guard at + 2 <= body.count else { return nil }
        let dialect = body[at], len = Int(body[at + 1])
        at += 2
        guard at + len <= body.count else { return nil }
        out.append(RigController(dialect: dialect, name: String(decoding: body[at..<(at + len)], as: UTF8.self)))
        at += len
      }
      return at == body.count ? out : nil
    }
    return read(countBytes: 1) ?? read(countBytes: 2)
  }

  /// A CONTROLLERS answer (the firmware's form, as far as SYSEX.md says it): for the tests.
  public static func controllersAnswer(_ rig: [RigController], seq: UInt8 = controllersSeq) -> [UInt8] {
    var body: [UInt8] = [UInt8(rig.count)]
    for c in rig {
      let name = Array(c.name.utf8.filter { $0 < 0x80 }.prefix(127))
      body += [c.dialect, UInt8(name.count)] + name
    }
    return frame(cmd: cmdControllersAnswer, seq: seq, body: body)
  }
}
