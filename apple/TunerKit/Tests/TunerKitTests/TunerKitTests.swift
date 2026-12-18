import XCTest
@testable import TunerKit

private let SR = 48_000.0
private let N = 2048

private func hz(note: Int, cents: Double = 0) -> Double { 440 * pow(2, (Double(note - 69) + cents / 100) / 12) }

private func sine(_ f: Double, amp: Float = 0.5, phase: Double = 0.3, start: Int = 0) -> [Float] {
  (0..<N).map { amp * Float(sin(2 * .pi * f * Double($0 + start) / SR + phase)) }
}

/// A plucked string, roughly: harmonics falling off as 1/k, the higher ones
/// dying faster, a little inharmonicity, and the pluck's noise at the start.
/// `start`: how far into the note the window is (samples).
private func plucked(_ f: Double, start: Int = 2400) -> [Float] {
  var rng = SystemRandomNumberGenerator()
  return (0..<N).map { i in
    let t = Double(i + start) / SR
    var s = 0.0
    for k in 1...12 {
      let fk = f * Double(k) * sqrt(1 + 0.00002 * Double(k * k))   // a plain steel string's stretch
      s += exp(-t * (1.2 + 0.9 * Double(k))) / Double(k) * sin(2 * .pi * fk * t + Double(k))
    }
    let pick = i + start < 480 ? Double.random(in: -0.3...0.3, using: &rng) : 0
    return Float(0.4 * s + pick)
  }
}

private func noise(_ amp: Float) -> [Float] {
  var rng = SystemRandomNumberGenerator()
  return (0..<N).map { _ in Float.random(in: -amp...amp, using: &rng) }
}

private func cents(_ got: Double, _ want: Double) -> Double { 1200 * log2(got / want) }

/// E♭ standard, low to high: E♭2 A♭2 D♭3 G♭3 B♭3 E♭4 (MIDI 39 44 49 54 58 63).
private let EB_STANDARD = [39, 44, 49, 54, 58, 63]

final class PitchDetectorTests: XCTestCase {
  func testSinesAcrossTheRange() {
    var d = PitchDetector(sampleRate: SR)
    for f in [62.0, 77.78, 110, 220, 440, 659.26, 1046.5, 1400] {
      guard let got = d.pitch(sine(f)) else { return XCTFail("no reading at \(f) Hz") }
      XCTAssertEqual(cents(got, f), 0, accuracy: f > 1000 ? 1 : 0.5, "\(f) Hz read as \(got)")
    }
  }

  func testA440() {
    var d = PitchDetector(sampleRate: SR)
    let got = d.pitch(sine(440))!
    XCTAssertEqual(got, 440, accuracy: 0.1)
    let r = TunerMIDI.noteAndBend(hz: got)
    XCTAssertEqual(r.note, 69)
    XCTAssertEqual(r.cents, 0, accuracy: 0.5)
  }

  func testEFlat2AFewCentsOff() {
    var d = PitchDetector(sampleRate: SR)
    XCTAssertEqual(hz(note: 39), 77.78, accuracy: 0.01)
    for off in [-7.0, -4, -2, 0, 3, 6] {
      let f = hz(note: 39, cents: off)
      for signal in [sine(f), plucked(f)] {
        guard let got = d.pitch(signal) else { return XCTFail("no reading, E♭2 \(off) cents") }
        let r = TunerMIDI.noteAndBend(hz: got)
        XCTAssertEqual(r.note, 39, "E♭2 \(off) cents read as note \(r.note)")
        XCTAssertEqual(r.cents, off, accuracy: 1, "E♭2 \(off) cents read as \(r.cents)")
      }
    }
  }

  func testDSharpStandardThroughTheStrings() {
    var d = PitchDetector(sampleRate: SR)
    for note in EB_STANDARD {
      for off in [-4.0, 0, 4] {
        let f = hz(note: note, cents: off)
        for (what, signal) in [("sine", sine(f)), ("plucked", plucked(f)), ("plucked, later", plucked(f, start: 24_000))] {
          guard let got = d.pitch(signal) else { return XCTFail("no reading: \(what) \(note) \(off)") }
          let r = TunerMIDI.noteAndBend(hz: got)
          XCTAssertEqual(r.note, note, "\(what) \(note) \(off) cents read as note \(r.note)")
          XCTAssertEqual(r.cents, off, accuracy: 1.5, "\(what) \(note) \(off) cents read as \(r.cents)")
        }
      }
    }
  }

  func testSilenceAndNoiseGiveNoReading() {
    var d = PitchDetector(sampleRate: SR)
    XCTAssertNil(d.pitch([Float](repeating: 0, count: N)))
    XCTAssertNil(d.pitch(noise(0.001)))                  // hiss below the silence level
    for _ in 0..<10 { XCTAssertNil(d.pitch(noise(0.5))) }   // loud white noise: no pitch
    XCTAssertNil(d.pitch(sine(30)))                      // below the range
  }
}

final class TunerMIDITests: XCTestCase {
  func testNoteAndBend() {
    XCTAssertEqual(TunerMIDI.noteAndBend(hz: 440).note, 69)
    XCTAssertEqual(TunerMIDI.noteAndBend(hz: 440).bend, 8192)
    let flat = TunerMIDI.noteAndBend(hz: hz(note: 39, cents: -4))
    XCTAssertEqual(flat.note, 39)
    XCTAssertEqual(flat.bend, 8192 - 164)                // -4 / 200 * 8192, as the pedal reads it back
    let r = TunerMIDI.noteAndBend(hz: hz(note: 69, cents: 49))
    XCTAssertEqual(r.note, 69)
    XCTAssertEqual(TunerMIDI.noteAndBend(hz: hz(note: 69, cents: 51)).note, 70)
  }

  func testThePedalsTunerMessage() {
    // tuner_frame(true) and (false) as the firmware makes them (sysex/codec.nim)
    let open: [UInt8] = [240, 125, 73, 67, 72, 0, 1, 124, 107, 60, 54, 15, 247]
    let closed: [UInt8] = [240, 125, 73, 67, 72, 0, 0, 106, 10, 32, 14, 8, 247]
    XCTAssertEqual(PedalSysEx.tunerState(open), true)
    XCTAssertEqual(PedalSysEx.tunerState(closed), false)
    var bad = open
    bad[6] = 0
    XCTAssertNil(PedalSysEx.tunerState(bad))             // its check doesn't match
    XCTAssertNil(PedalSysEx.tunerState([0xF0, 0x00, 0x01, 0x74, 0x10, 0x11, 6, 0, 59, 0xF7]))
  }

  func testTheAssemblerJoinsPieces() {
    let open: [UInt8] = [240, 125, 73, 67, 72, 0, 1, 124, 107, 60, 54, 15, 247]
    var a = SysExAssembler()
    var got: [Bool?] = []
    for piece in [Array(open[0..<3]), [0xF8], Array(open[3..<9]), Array(open[9...])] {
      for b in piece { a.feed(b) { got.append(PedalSysEx.tunerState($0)) } }
    }
    XCTAssertEqual(got, [true])
    got = []
    for b in [UInt8(0xF0), 1, 2, 0x90, 60, 100] + open { a.feed(b) { got.append(PedalSysEx.tunerState($0)) } }
    XCTAssertEqual(got, [true])                          // the abandoned one dropped
  }

  func testTheReporter() {
    var r = TunerReporter()
    var out: [[UInt8]] = []
    let send: TunerReporter.Send = { out.append([$0, $1, $2]) }
    r.reading(hz(note: 39, cents: -4), send)
    XCTAssertEqual(out, [[0xE0, UInt8((8192 - 164) & 0x7F), UInt8((8192 - 164) >> 7)], [0x90, 39, 100]])
    out = []
    r.reading(hz(note: 39, cents: 0), send)              // the same note: its bend again
    XCTAssertEqual(out, [[0xE0, 0, 64]])
    out = []
    r.reading(hz(note: 44), send)                        // another: the old let go
    XCTAssertEqual(out, [[0xE0, 0, 64], [0x80, 39, 0], [0x90, 44, 100]])
    out = []
    for _ in 0..<7 { r.reading(nil, send) }
    XCTAssertEqual(out, [])
    r.reading(nil, send)                                 // a while with nothing: let go
    XCTAssertEqual(out, [[0x80, 44, 0], [0xE0, 0, 64]])
    out = []
    r.release(send)
    XCTAssertEqual(out, [])
  }
}
