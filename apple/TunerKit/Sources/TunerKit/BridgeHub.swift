// The plugin's one bridge (SysExBridge.swift) and its test screen's log
// (BridgeMonitor.swift), shared by every instance of the plugin in the process
// (a host's instances of one extension share its process): two instances on two
// tracks still pass each message once. It runs while an instance is loaded. Each
// device's mode, once the owner picks one, is kept in the extension's defaults by the
// device's name: the plugin's, not a song's. While it runs it asks the pedal which
// controllers the rig plays (CONTROLLERS) every `pollSeconds`, besides when the pedal's
// found and when the ports change (SysExBridge.askControllers).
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
  static let modesKey = "bridgeModes"
  /// How often the pedal's asked CONTROLLERS while the bridge runs.
  public static var pollSeconds = 10.0

  public let bridge: SysExBridge
  public let monitor: BridgeMonitor
  private let defaults: UserDefaults
  private let lock = NSLock()
  private var clients: [ObjectIdentifier: Weak] = [:]
  private var _host = "in front"
  private var poll: DispatchSourceTimer?
  private var observers: [NSObjectProtocol] = []

  private struct Weak { weak var client: BridgeHubClient? }

  public init(layer: BridgeMIDI = BridgeHub.makeLayer(), defaults: UserDefaults = .standard) {
    bridge = SysExBridge(layer: layer)
    monitor = BridgeMonitor(bridge: bridge)
    self.defaults = defaults
    bridge.chosen = Self.modes(defaults)
    bridge.onFirstMode = { [defaults] name, mode in Self.keep(mode, for: name, in: defaults) }
    bridge.onLog = { [weak self] in self?.monitor.log($0) }
    bridge.onSysEx = { [weak self] in self?.monitor.heard($0) }
    bridge.onPedalFrame = { [weak self] m, _ in
      guard let self, let open = PedalSysEx.tunerState(m) else { return }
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

  deinit {
    observers.forEach(NotificationCenter.default.removeObserver)
    poll?.cancel()
  }

  private func host(_ s: String) {
    lock.lock(); _host = s; lock.unlock()
    monitor.log("the host is \(s)")
  }

  private static func keep(_ mode: BridgeMode, for device: String, in defaults: UserDefaults) {
    var kept = defaults.dictionary(forKey: modesKey) as? [String: String] ?? [:]
    kept[device] = mode.rawValue
    defaults.set(kept, forKey: modesKey)
  }

  private static func modes(_ defaults: UserDefaults) -> [String: BridgeMode] {
    let kept = defaults.dictionary(forKey: modesKey) as? [String: String] ?? [:]
    return kept.compactMapValues(BridgeMode.init(rawValue:))
  }

  /// The devices as the plugin's window lists them (SysExBridge.devices).
  public var devices: [BridgeDevice] { bridge.devices }

  /// The owner picks a device's mode: kept by its name, for every instance, from then on.
  public func setMode(_ mode: BridgeMode, for device: String) {
    Self.keep(mode, for: device, in: defaults)
    var chosen = bridge.chosen
    chosen[device] = mode
    bridge.chosen = chosen
    monitor.log("\(device): \(mode.title)")
  }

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

  /// Starts or stops the bridge: running while a plugin's loaded.
  public func update() {
    let want = !liveClients().isEmpty
    if want && !bridge.isRunning {
      monitor.log("bridge starting")
      bridge.start()
      startPolling()
    } else if !want && bridge.isRunning {
      monitor.log("bridge stopped")
      stopPolling()
      bridge.stop()
    }
  }

  private func startPolling() {
    guard Self.pollSeconds > 0 else { return }
    let t = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    t.schedule(deadline: .now() + Self.pollSeconds, repeating: Self.pollSeconds, leeway: .seconds(1))
    t.setEventHandler { [weak self] in self?.bridge.askControllers() }
    lock.lock(); poll?.cancel(); poll = t; lock.unlock()
    t.resume()
  }

  private func stopPolling() {
    lock.lock(); poll?.cancel(); poll = nil; lock.unlock()
  }

  /// The test screen's Run test: the bridge started if it isn't, then the test (BridgeMonitor.runTest).
  public func runTest() {
    update()
    monitor.runTest()
  }

  /// PITCH (or any frame of ours) to the pedal's main port directly, while the bridge runs.
  public func toPedal(_ frame: [UInt8]) {
    guard bridge.isRunning else { return }
    bridge.sendToPedal(frame)
  }
}
