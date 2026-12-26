// The plugin's one bridge (SysExBridge.swift) and its test screen's log
// (BridgeMonitor.swift), shared by every instance of the plugin in the process
// (a host's instances of one extension share its process): two instances on two
// tracks still pass each message once. It runs while an instance is loaded and the
// bridge is on (the switch, kept in the extension's defaults: on unless turned off),
// or the test has been started; the switch is the plugin's, not a song's.
//
// It also hands the tuner what the pedal says directly (TUNER: a host that drops
// SysEx never passes it to the plugin's MIDI input) and sends PITCH to the pedal
// directly, besides the host's path (TUNER.md, "The bridge").

import Foundation

/// An instance of the plugin, as the hub sees it.
public protocol BridgeHubClient: AnyObject {
  /// The pedal said its tuner opened (true) or closed (false), over the bridge.
  func pedalTuner(_ open: Bool)
  /// Render cycles so far (for the heartbeat).
  var audioCycles: Int { get }
}

public final class BridgeHub {
  public static var makeLayer: () -> BridgeMIDI = { CoreMIDILayer() }
  public static let shared = BridgeHub()
  static let enabledKey = "bridge"

  public let bridge: SysExBridge
  public let monitor: BridgeMonitor
  private let defaults: UserDefaults
  private let lock = NSLock()
  private var clients: [ObjectIdentifier: Weak] = [:]
  private var _testing = false
  private var _host = "in front"
  private var observers: [NSObjectProtocol] = []

  private struct Weak { weak var client: BridgeHubClient? }

  public init(layer: BridgeMIDI = BridgeHub.makeLayer(), defaults: UserDefaults = .standard) {
    bridge = SysExBridge(layer: layer)
    monitor = BridgeMonitor(bridge: bridge)
    self.defaults = defaults
    bridge.forwarding = enabled
    bridge.onLog = { [weak self] in self?.monitor.log($0) }
    bridge.onSysEx = { [weak self] in self?.monitor.heard($0) }
    bridge.onPedalFrame = { [weak self] m, _ in
      guard let self, self.bridge.forwarding, let open = PedalSysEx.tunerState(m) else { return }
      for c in self.liveClients() { c.pedalTuner(open) }
    }
    monitor.audioCycles = { [weak self] in self?.liveClients().reduce(0) { $0 + $1.audioCycles } ?? 0 }
    monitor.hostState = { [weak self] in self.map { s in s.lock.lock(); defer { s.lock.unlock() }; return s._host } ?? "" }
    #if os(iOS)
    let center = NotificationCenter.default
    observers.append(center.addObserver(forName: .NSExtensionHostDidEnterBackground, object: nil, queue: nil) { [weak self] _ in
      self?.host("in the background")
    })
    observers.append(center.addObserver(forName: .NSExtensionHostWillEnterForeground, object: nil, queue: nil) { [weak self] _ in
      self?.host("in front")
    })
    #endif
  }

  deinit { observers.forEach(NotificationCenter.default.removeObserver) }

  private func host(_ s: String) {
    lock.lock(); _host = s; lock.unlock()
    monitor.log("the host is \(s)")
  }

  /// The bridge's switch: on unless turned off (kept).
  public var enabled: Bool {
    get { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
    set {
      defaults.set(newValue, forKey: Self.enabledKey)
      bridge.forwarding = newValue
      monitor.log("bridge turned \(newValue ? "on" : "off")")
      update()
    }
  }

  public var testing: Bool { lock.lock(); defer { lock.unlock() }; return _testing }

  private func liveClients() -> [BridgeHubClient] {
    lock.lock(); defer { lock.unlock() }
    return clients.values.compactMap(\.client)
  }

  public func attach(_ c: BridgeHubClient) {
    lock.lock(); clients[ObjectIdentifier(c)] = Weak(client: c); lock.unlock()
    update()
  }

  public func detach(_ c: BridgeHubClient) {
    lock.lock(); clients[ObjectIdentifier(c)] = nil; lock.unlock()
    update()
  }

  /// Starts or stops the bridge: running while a plugin's loaded and it's on (or the test's started).
  public func update() {
    let want = !liveClients().isEmpty && (enabled || testing)
    if want && !bridge.isRunning {
      monitor.log("bridge starting" + (enabled ? "" : " (off: for the test, passing nothing on)"))
      bridge.start()
    } else if !want && bridge.isRunning {
      monitor.log("bridge stopped")
      bridge.stop()
    }
  }

  /// The test screen's Run test: the bridge started if it isn't, then the test (BridgeMonitor.runTest).
  public func runTest() {
    lock.lock(); _testing = true; lock.unlock()
    update()
    monitor.runTest()
  }

  /// PITCH (or any frame of ours) to the pedal directly, while the bridge is on.
  public func toPedal(_ frame: [UInt8]) {
    guard bridge.forwarding, bridge.isRunning else { return }
    bridge.sendToPedal(frame)
  }
}
