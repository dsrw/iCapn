// Pitch detection for the tuner (TUNER.md): YIN, as published in
//
//   A. de Cheveigné and H. Kawahara, "YIN, a fundamental frequency estimator
//   for speech and music", J. Acoust. Soc. Am. 111 (4), April 2002, 1917-1930.
//
// implemented here from the paper (no library): its steps 2 to 5, the
// difference function (eq. 6), the cumulative mean normalized difference
// (eq. 8), the absolute threshold, and parabolic interpolation. Step 6 (the
// best local estimate) isn't used: a tuner hears one steady note.
//
// Mono, one window at a time: about 2048 samples at 48 kHz (43 ms), long enough
// for two periods of the lowest note asked for (60 Hz: below a drop-C guitar's
// low string) and short enough for 20-30 readings a second.

import Accelerate

public struct PitchDetector {
  /// The lowest and highest fundamentals it looks for, in Hz.
  public let minHz: Double
  public let maxHz: Double
  /// The paper's absolute threshold on the normalized difference (its §II.D
  /// suggests 0.1; a little more takes a plucked string's decay).
  public var threshold: Float = 0.15
  /// Below this RMS the window is silence: no reading.
  public var silence: Float = 0.003

  public let sampleRate: Double
  public let window: Int
  private let tauMin: Int
  private let tauMax: Int
  private var d: [Float]       // the difference function, then normalized, by lag

  public init(sampleRate: Double, window: Int = 2048, minHz: Double = 60, maxHz: Double = 1500) {
    self.sampleRate = sampleRate
    self.window = window
    self.minHz = minHz
    self.maxHz = maxHz
    tauMin = max(2, Int(sampleRate / maxHz))
    tauMax = min(window / 2, Int((sampleRate / minHz).rounded(.up)) + 1)
    d = [Float](repeating: 0, count: tauMax + 2)
  }

  /// The fundamental of `samples` (its last `window` samples, or all of them
  /// if fewer), in Hz, or nil: silence, noise, or nothing in range.
  public mutating func pitch(_ samples: UnsafeBufferPointer<Float>) -> Double? {
    let n = min(samples.count, window)
    guard n > 2 * tauMin, let base = samples.baseAddress else { return nil }
    let x = base + (samples.count - n)
    var rms: Float = 0
    vDSP_rmsqv(x, 1, &rms, vDSP_Length(n))
    if rms < silence { return nil }
    let top = min(tauMax, n / 2)
    let w = n - top                 // the integration window (the paper's W)
    // Step 2, eq. (6): d(tau) = sum over j of (x[j] - x[j + tau])^2.
    d[0] = 0
    for tau in 1...top {
      var s: Float = 0
      vDSP_distancesq(x, 1, x + tau, 1, &s, vDSP_Length(w))
      d[tau] = s
    }
    // Step 3, eq. (8): d'(tau) = d(tau) / ((1 / tau) * sum of d(1...tau)); d'(0) = 1.
    var sum: Float = 0
    d[0] = 1
    for tau in 1...top {
      sum += d[tau]
      d[tau] = sum > 0 ? d[tau] * Float(tau) / sum : 1
    }
    // Step 4: the first lag below the threshold, then on to its dip's lowest.
    var tau = tauMin
    while tau < top && d[tau] >= threshold { tau += 1 }
    if tau >= top { return nil }
    while tau + 1 < top && d[tau + 1] < d[tau] { tau += 1 }
    // Step 5: parabolic interpolation through the dip and its neighbours.
    var t = Double(tau)
    if tau > 1 && tau + 1 <= top {
      let a = Double(d[tau - 1]), b = Double(d[tau]), c = Double(d[tau + 1])
      let den = a - 2 * b + c
      if den > 0 { t += 0.5 * (a - c) / den }
    }
    let hz = sampleRate / t
    return hz >= minHz * 0.97 && hz <= maxHz * 1.03 ? hz : nil
  }

  public mutating func pitch(_ samples: [Float]) -> Double? {
    samples.withUnsafeBufferPointer { pitch($0) }
  }
}
