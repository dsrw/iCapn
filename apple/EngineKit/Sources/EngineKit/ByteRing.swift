// Messages between the audio thread and the engine's queue: a fixed buffer under a lock the
// audio thread only ever tries. Each message goes in whole (a 2-byte length, then its bytes) or
// not at all; a writer that finds it busy or full keeps the message for its next try.

import Foundation
import os

public final class ByteRing {
  private let size: Int
  private let buf: UnsafeMutablePointer<UInt8>
  private let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
  private var head = 0      // where the next byte is read (ever increasing)
  private var tail = 0      // where the next byte is written

  public init(size: Int = 1 << 16) {
    self.size = size
    buf = .allocate(capacity: size)
    lock.initialize(to: os_unfair_lock())
  }

  deinit {
    buf.deallocate()
    lock.deallocate()
  }

  /// One message in, if there's room and the lock is free right now (the audio thread's way:
  /// it never waits). False: try again later.
  public func tryWrite(_ p: UnsafePointer<UInt8>, _ n: Int) -> Bool {
    guard n > 0, n < 0x10000, os_unfair_lock_trylock(lock) else { return false }
    defer { os_unfair_lock_unlock(lock) }
    return put(p, n)
  }

  /// One message in, waiting for the lock (never the audio thread). False: full.
  @discardableResult
  public func write(_ bytes: [UInt8]) -> Bool {
    os_unfair_lock_lock(lock)
    defer { os_unfair_lock_unlock(lock) }
    return bytes.withUnsafeBufferPointer { put($0.baseAddress!, $0.count) }
  }

  private func put(_ p: UnsafePointer<UInt8>, _ n: Int) -> Bool {
    if tail - head + n + 2 > size { return false }
    byte(tail, UInt8(n >> 8)); byte(tail + 1, UInt8(n & 0xFF))
    for k in 0..<n { byte(tail + 2 + k, p[k]) }
    tail += n + 2
    return true
  }

  private func byte(_ at: Int, _ v: UInt8) { buf[at % size] = v }
  private func at(_ i: Int) -> UInt8 { buf[i % size] }

  /// Every message waiting, in order (never the audio thread: it allocates).
  public func readAll() -> [[UInt8]] {
    os_unfair_lock_lock(lock)
    defer { os_unfair_lock_unlock(lock) }
    var out: [[UInt8]] = []
    while tail - head >= 2 {
      let n = Int(at(head)) << 8 | Int(at(head + 1))
      var m = [UInt8](repeating: 0, count: n)
      for k in 0..<n { m[k] = at(head + 2 + k) }
      out.append(m)
      head += n + 2
    }
    return out
  }

  /// The audio thread's read: each waiting message handed to `each` (its bytes valid only during
  /// the call), if the lock is free right now; else nothing this time.
  public func tryDrain(into scratch: UnsafeMutablePointer<UInt8>, capacity: Int, _ each: (UnsafePointer<UInt8>, Int) -> Void) {
    guard os_unfair_lock_trylock(lock) else { return }
    defer { os_unfair_lock_unlock(lock) }
    while tail - head >= 2 {
      let n = Int(at(head)) << 8 | Int(at(head + 1))
      if n <= capacity {
        for k in 0..<n { scratch[k] = at(head + 2 + k) }
        each(scratch, n)
      }
      head += n + 2
    }
  }
}
