import CoreMIDI
import XCTest
@testable import TunerKit

/// The CoreMIDI layer itself, on this Mac's CoreMIDI: SysEx out to a destination
/// and in from a source that this test makes (virtual, its own: nothing reaches
/// real gear). Off unless ICAPN_COREMIDI_TEST=1 (`swift test` stays off MIDI).
final class CoreMIDILayerTests: XCTestCase, BridgeMIDIEvents {
  private var started: BridgeStartStatus?
  private var heard: [UInt8] = []
  private let lock = NSLock()

  func midiStarted(_ status: BridgeStartStatus) { started = status }
  func midiChanged() {}
  func midiReceived(_ bytes: [UInt8], from source: EndpointID, at hostTime: UInt64) {
    lock.lock(); heard += bytes; lock.unlock()
  }

  func testSysExBothWaysThroughCoreMIDI() throws {
    guard ProcessInfo.processInfo.environment["ICAPN_COREMIDI_TEST"] == "1" else {
      throw XCTSkip("set ICAPN_COREMIDI_TEST=1 to run it on CoreMIDI")
    }
    var client = MIDIClientRef()
    XCTAssertEqual(MIDIClientCreateWithBlock("iCap'n test" as CFString, &client, nil), noErr)
    defer { MIDIClientDispose(client) }
    let gotLock = NSLock()
    var got: [UInt8] = []
    var dest = MIDIEndpointRef()
    XCTAssertEqual(MIDIDestinationCreateWithProtocol(client, "iCap'n test in" as CFString, ._1_0, &dest) { list, _ in
      for p in list.unsafeSequence() {
        let w = UnsafeRawPointer(p).advanced(by: MemoryLayout<MIDIEventPacket>.offset(of: \.words)!)
          .assumingMemoryBound(to: UInt32.self)
        var b: [UInt8] = []
        UMP.bytes(UnsafeBufferPointer(start: w, count: Int(p.pointee.wordCount)), into: &b)
        gotLock.lock(); got += b; gotLock.unlock()
      }
    }, noErr)
    var src = MIDIEndpointRef()
    XCTAssertEqual(MIDISourceCreateWithProtocol(client, "iCap'n test out" as CFString, ._1_0, &src), noErr)

    let layer = CoreMIDILayer()
    layer.start(self)
    defer { layer.stop() }
    XCTAssertEqual(started, BridgeStartStatus(client: 0, input: 0, output: 0))
    let d = try XCTUnwrap(layer.destinations.first { $0.name == "iCap'n test in" })
    let s = try XCTUnwrap(layer.sources.first { $0.name == "iCap'n test out" })
    XCTAssertFalse(d.hardware, "a virtual endpoint")
    XCTAssertEqual(d.device, d.id, "no device: its own")
    XCTAssertEqual(layer.connect(s.id), noErr)

    let long: [UInt8] = [0xF0, 0x00, 0x20, 0x6B] + (0..<700).map { UInt8($0 % 128) } + [0xF7]
    for packets in [false, true] {
      layer.sendsPacketLists = packets
      gotLock.lock(); got = []; gotLock.unlock()
      XCTAssertEqual(layer.send(PedalSysEx.deviceInquiry, to: d.id), noErr)
      XCTAssertEqual(layer.send(long, to: d.id), noErr)
      let notes: [UInt8] = [0x90, 60, 100, 0xC0, 5, 0xF8]               // (All's: a message at a time)
      for m in [[0x90, 60, 100], [0xC0, 5], [0xF8]] as [[UInt8]] { XCTAssertEqual(layer.send(m, to: d.id), noErr) }
      let want = PedalSysEx.deviceInquiry + long + notes
      let until = Date().addingTimeInterval(2)
      while Date() < until { gotLock.lock(); let n = got.count; gotLock.unlock(); if n >= want.count { break }; usleep(10_000) }
      gotLock.lock(); XCTAssertEqual(got, want, packets ? "packet lists" : "event lists"); gotLock.unlock()
    }

    // In: the source's SysEx, as UMP, comes out as bytes (split: put back together by the bridge).
    let size = 4096
    let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
    defer { buf.deallocate() }
    let list = buf.assumingMemoryBound(to: MIDIEventList.self)
    for run in UMP.sysExRuns(long) {
      var p = MIDIEventListInit(list, ._1_0)
      for k in stride(from: 0, to: run.count, by: 2) {
        p = run.withUnsafeBufferPointer { MIDIEventListAdd(list, size, p, 0, 2, $0.baseAddress! + k) }
      }
      XCTAssertEqual(MIDIReceivedEventList(src, list), noErr)
    }
    let until = Date().addingTimeInterval(2)
    while Date() < until { lock.lock(); let n = heard.count; lock.unlock(); if n >= long.count { break }; usleep(10_000) }
    lock.lock(); XCTAssertEqual(heard, long); lock.unlock()
  }
}
