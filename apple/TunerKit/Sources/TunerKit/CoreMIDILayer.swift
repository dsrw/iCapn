// The bridge's MIDI on CoreMIDI (SysExBridge.swift): a client of the plugin's own,
// an input port speaking MIDI 1.0 as UMP (MIDIInputPortCreateWithProtocol) and an
// output port, sending with MIDISendEventList (or, a choice on the test screen,
// MIDISend's packet lists). Each endpoint comes with its device (a controller's
// several ports are one device in the plugin's list). No virtual ports: an app extension can't make them
// (kMIDINotPermitted, -10844), and the bridge needs none.
//
// The client is made on the main thread: CoreMIDI tells a client of setup changes
// (an endpoint came or went: a hub replugged) on the run loop it was made on.

import CoreMIDI
import Foundation

public final class CoreMIDILayer: BridgeMIDI {
  private var client = MIDIClientRef()
  private var input = MIDIPortRef()
  private var output = MIDIPortRef()
  private weak var events: BridgeMIDIEvents?
  private let lock = NSLock()
  private var tokens: [EndpointID: Int] = [:]        // a source listened to, by the refCon given it
  private var byToken: [Int: EndpointID] = [:]
  private var nextToken = 1
  private var started = false
  private var generation = 0                         // (a start still waiting for the main thread, then a stop: it's dropped)

  /// Send with MIDISend's packet lists (byte packets of up to 256) instead of event lists.
  public var sendsPacketLists = false

  public init() {}

  deinit { stop() }

  public func start(_ events: BridgeMIDIEvents) {
    self.events = events
    lock.lock(); let g = generation; lock.unlock()
    if Thread.isMainThread { make(g) } else { DispatchQueue.main.async { self.make(g) } }
  }

  private func make(_ g: Int) {
    lock.lock()
    guard !started, g == generation else { lock.unlock(); return }
    started = true
    lock.unlock()
    let c = MIDIClientCreateWithBlock("iCap'n" as CFString, &client) { [weak self] note in
      if note.pointee.messageID == .msgSetupChanged { self?.events?.midiChanged() }
    }
    var i: OSStatus = -1, o: OSStatus = -1
    if c == noErr {
      i = MIDIInputPortCreateWithProtocol(client, "iCap'n in" as CFString, ._1_0, &input) { [weak self] list, refCon in
        self?.received(list, refCon)
      }
      o = MIDIOutputPortCreate(client, "iCap'n out" as CFString, &output)
    }
    events?.midiStarted(BridgeStartStatus(client: c, input: i, output: o))
  }

  public func stop() {
    lock.lock()
    let was = started
    started = false
    generation += 1
    tokens = [:]
    byToken = [:]
    lock.unlock()
    guard was else { return }
    if input != 0 { MIDIPortDispose(input); input = 0 }
    if output != 0 { MIDIPortDispose(output); output = 0 }
    if client != 0 { MIDIClientDispose(client); client = 0 }
  }

  // MARK: endpoints

  public var sources: [BridgeEndpoint] {
    (0..<MIDIGetNumberOfSources()).map { Self.endpoint(MIDIGetSource($0)) }
  }

  public var destinations: [BridgeEndpoint] {
    (0..<MIDIGetNumberOfDestinations()).map { Self.endpoint(MIDIGetDestination($0)) }
  }

  static func endpoint(_ e: MIDIEndpointRef) -> BridgeEndpoint {
    let name = string(e, kMIDIPropertyDisplayName) ?? string(e, kMIDIPropertyName) ?? "?"
    let d = device(e)
    return BridgeEndpoint(id: uniqueID(e), name: name, hardware: isHardware(e),
                          device: d.map(uniqueID), deviceName: d.flatMap { string($0, kMIDIPropertyName) })
  }

  /// The device an endpoint is part of (nil: a virtual one's).
  static func device(_ e: MIDIEndpointRef) -> MIDIDeviceRef? {
    var entity = MIDIEntityRef()
    guard MIDIEndpointGetEntity(e, &entity) == noErr, entity != 0 else { return nil }
    var device = MIDIDeviceRef()
    guard MIDIEntityGetDevice(entity, &device) == noErr, device != 0 else { return nil }
    return device
  }

  /// Part of a device (an entity's), and not the network session's or the IAC bus's.
  static func isHardware(_ e: MIDIEndpointRef) -> Bool {
    guard let device = device(e) else { return false }     // (virtual: another app's)
    let driver = string(device, kMIDIPropertyDriverOwner) ?? ""
    return !driver.contains("RTPDriver") && !driver.contains("IACDriver")
  }

  static func uniqueID(_ o: MIDIObjectRef) -> EndpointID {
    var id: MIDIUniqueID = 0
    MIDIObjectGetIntegerProperty(o, kMIDIPropertyUniqueID, &id)
    return id
  }

  static func string(_ o: MIDIObjectRef, _ property: CFString) -> String? {
    var s: Unmanaged<CFString>?
    guard MIDIObjectGetStringProperty(o, property, &s) == noErr, let s else { return nil }
    return s.takeRetainedValue() as String
  }

  static func find(_ id: EndpointID) -> MIDIObjectRef? {
    var obj = MIDIObjectRef()
    var type = MIDIObjectType.other
    guard MIDIObjectFindByUniqueID(id, &obj, &type) == noErr, obj != 0 else { return nil }
    return obj
  }

  // MARK: in

  public func connect(_ source: EndpointID) -> Int32 {
    guard input != 0 else { return -1 }
    guard let src = Self.find(source) else { return OSStatus(kMIDIObjectNotFound) }
    lock.lock()
    let token = nextToken
    nextToken += 1
    tokens[source] = token
    byToken[token] = source
    lock.unlock()
    return MIDIPortConnectSource(input, src, UnsafeMutableRawPointer(bitPattern: token))
  }

  public func disconnect(_ source: EndpointID) {
    lock.lock()
    if let t = tokens.removeValue(forKey: source) { byToken[t] = nil }
    lock.unlock()
    if input != 0, let src = Self.find(source) { MIDIPortDisconnectSource(input, src) }
  }

  private func received(_ list: UnsafePointer<MIDIEventList>, _ refCon: UnsafeMutableRawPointer?) {
    let token = Int(bitPattern: refCon)
    lock.lock()
    let source = byToken[token]
    lock.unlock()
    guard let source, let events else { return }
    for packet in list.unsafeSequence() {
      let count = Int(packet.pointee.wordCount)
      let words = UnsafeRawPointer(packet).advanced(by: MemoryLayout<MIDIEventPacket>.offset(of: \.words)!)
        .assumingMemoryBound(to: UInt32.self)
      var bytes: [UInt8] = []
      UMP.bytes(UnsafeBufferPointer(start: words, count: min(count, 64)), into: &bytes)
      if !bytes.isEmpty { events.midiReceived(bytes, from: source, at: packet.pointee.timeStamp) }
    }
  }

  // MARK: out

  public func send(_ message: [UInt8], to destination: EndpointID) -> Int32 {
    guard output != 0 else { return -1 }
    guard let dest = Self.find(destination) else { return OSStatus(kMIDIObjectNotFound) }
    return sendsPacketLists ? sendPackets(message, dest) : sendEvents(message, dest)
  }

  /// SysEx in event lists of at most 252 bytes of the message each (UMP.sysExRuns); anything
  /// else in one, a message of its own (UMP.message).
  private func sendEvents(_ message: [UInt8], _ dest: MIDIEndpointRef) -> OSStatus {
    let size = 4096
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
    defer { buffer.deallocate() }
    let list = buffer.assumingMemoryBound(to: MIDIEventList.self)
    let sysEx = message.first == 0xF0
    for run in sysEx ? UMP.sysExRuns(message) : [UMP.message(message)] where !run.isEmpty {
      var packet = MIDIEventListInit(list, ._1_0)
      let words = sysEx ? 2 : 1
      for at in stride(from: 0, to: run.count, by: words) {     // (room: 42 messages take under 1 KB)
        packet = run.withUnsafeBufferPointer { MIDIEventListAdd(list, size, packet, 0, words, $0.baseAddress! + at) }
      }
      let err = MIDISendEventList(output, dest, list)
      if err != noErr { return err }
    }
    return noErr
  }

  /// Packet lists, a packet of at most 256 bytes each.
  private func sendPackets(_ message: [UInt8], _ dest: MIDIEndpointRef) -> OSStatus {
    var at = 0
    while at < message.count {
      let n = min(256, message.count - at)
      let size = n + 64
      let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
      defer { buffer.deallocate() }
      let list = buffer.assumingMemoryBound(to: MIDIPacketList.self)
      let first = MIDIPacketListInit(list)
      _ = message.withUnsafeBufferPointer { b in MIDIPacketListAdd(list, size, first, 0, n, b.baseAddress! + at) }   // (room: sized for it)
      let err = MIDISend(output, dest, list)
      if err != noErr { return err }
      at += n
    }
    return noErr
  }
}
