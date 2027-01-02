// The plugin's AUv3 extension (TUNER.md, apple/README.md): its principal class,
// which makes the audio unit (TunerKit's TunerAudioUnit) and is its view: the
// bridge's devices, a row each with its mode (None | SysEx | All) and whether it's
// one of the rig's controllers, and behind "Bridge test", the test screen (TunerKit's
// BridgeMonitor: the log, the ports, the answers).

import AudioToolbox
import CoreAudioKit
import TunerKit
import UIKit

@objc(PluginViewController)
public final class PluginViewController: AUViewController, AUAudioUnitFactory {
  private var audioUnit: TunerAudioUnit?
  private var hub: BridgeHub { audioUnit?.hub ?? .shared }

  private let devicesStack = UIStackView()
  private let modesNote = UILabel()
  private var shownDevices: [BridgeDevice]?
  private let summary = UILabel()
  private let testToggle = UIButton(type: .system)
  private let testPanel = UIStackView()
  private let ports = UILabel()
  private let logView = UITextView()
  private let sendAs = UISegmentedControl(items: ["Event lists", "Packet lists"])
  private var timer: Timer?
  private var shownChanges = -1

  public func createAudioUnit(with desc: AudioComponentDescription) throws -> AUAudioUnit {
    let au = try TunerAudioUnit(componentDescription: desc, options: [])
    audioUnit = au
    return au
  }

  public override func loadView() {
    let root = UIView()
    root.backgroundColor = .systemBackground
    view = root
    preferredContentSize = CGSize(width: 480, height: 360)

    let scroll = UIScrollView()
    scroll.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(scroll)
    let stack = UIStackView()
    stack.axis = .vertical
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    scroll.addSubview(stack)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: root.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: root.safeAreaLayoutGuide.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: root.safeAreaLayoutGuide.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
      stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
      stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12),
      stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
    ])

    let title = UILabel()
    title.text = "iCap'n Tuner"
    title.font = .preferredFont(forTextStyle: .headline)
    stack.addArrangedSubview(title)

    let heading = UILabel()
    heading.text = "Passed between the pedal and your gear"
    heading.numberOfLines = 0
    heading.font = .preferredFont(forTextStyle: .subheadline)
    let info = UIButton(type: .system)
    info.setImage(UIImage(systemName: "info.circle"), for: .normal)
    info.accessibilityLabel = "What None, SysEx and All do"
    info.addTarget(self, action: #selector(toggleModesNote), for: .touchUpInside)
    info.setContentHuggingPriority(.required, for: .horizontal)
    let headRow = UIStackView(arrangedSubviews: [heading, info])
    headRow.spacing = 6
    headRow.alignment = .center
    stack.addArrangedSubview(headRow)

    modesNote.text = "None: your host carries this device's MIDI to and from the pedal.\n\n"
      + "SysEx: the plugin carries this device's SysEx to and from the pedal. Cubasis drops SysEx, so it needs this. "
      + "In AUM it does no harm.\n\n"
      + "All: the plugin carries all of this device's MIDI. Don't route this device in your host too, "
      + "or every note and knob turn arrives twice.\n\n"
      + "The rig's controllers start at SysEx, and other devices at None. Your choice is kept for each device."
    modesNote.numberOfLines = 0
    modesNote.font = .preferredFont(forTextStyle: .footnote)
    modesNote.textColor = .secondaryLabel
    modesNote.isHidden = true
    stack.addArrangedSubview(modesNote)

    devicesStack.axis = .vertical
    devicesStack.spacing = 6
    stack.addArrangedSubview(devicesStack)

    summary.numberOfLines = 0
    summary.font = .preferredFont(forTextStyle: .footnote)
    stack.addArrangedSubview(summary)

    testToggle.setTitle("Bridge test ▸", for: .normal)
    testToggle.contentHorizontalAlignment = .leading
    testToggle.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
    testToggle.addTarget(self, action: #selector(toggleTest), for: .touchUpInside)
    stack.addArrangedSubview(testToggle)

    testPanel.axis = .vertical
    testPanel.spacing = 8
    testPanel.isHidden = true
    stack.addArrangedSubview(testPanel)

    let how = UILabel()
    how.text = "Run test: lists the MIDI ports this plugin sees, asks every device who it is (a Device Inquiry), "
      + "and asks the pedal (INFO). MiniLab text puts \"iCap'n bridge\" on a MiniLab's screen (sending alone). "
      + "The log keeps going in the background: a ♥ line every 5 seconds. Copy log, and paste it to us."
    how.numberOfLines = 0
    how.font = .preferredFont(forTextStyle: .caption1)
    how.textColor = .secondaryLabel
    testPanel.addArrangedSubview(how)

    let run = button("Run test", #selector(runTest))
    let text = button("MiniLab text", #selector(miniLabText))
    let copy = button("Copy log", #selector(copyLog))
    let clear = button("Clear", #selector(clearLog))
    let buttons = UIStackView(arrangedSubviews: [run, text, copy, clear])
    buttons.spacing = 16
    buttons.distribution = .fillEqually
    testPanel.addArrangedSubview(buttons)

    let sendLabel = UILabel()
    sendLabel.text = "Send with"
    sendLabel.font = .preferredFont(forTextStyle: .caption1)
    sendAs.selectedSegmentIndex = 0
    sendAs.addTarget(self, action: #selector(sendAsChanged), for: .valueChanged)
    let sendRow = UIStackView(arrangedSubviews: [sendLabel, sendAs])
    sendRow.spacing = 8
    sendRow.alignment = .center
    testPanel.addArrangedSubview(sendRow)

    ports.numberOfLines = 0
    ports.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    testPanel.addArrangedSubview(ports)

    logView.isEditable = false
    logView.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
    logView.backgroundColor = .secondarySystemBackground
    logView.layer.cornerRadius = 6
    logView.heightAnchor.constraint(equalToConstant: 260).isActive = true
    testPanel.addArrangedSubview(logView)
  }

  private func button(_ title: String, _ action: Selector) -> UIButton {
    let b = UIButton(type: .system)
    b.setTitle(title, for: .normal)
    b.addTarget(self, action: action, for: .touchUpInside)
    return b
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    startRefreshing()
  }

  public override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    startRefreshing()
  }

  private func startRefreshing() {
    shownDevices = nil
    refresh()
    if timer == nil {
      timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
    }
  }

  public override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    timer?.invalidate()
    timer = nil
  }

  @objc private func toggleModesNote() { modesNote.isHidden.toggle() }

  /// A row a device: its name, the rig's gear it is, and None | SysEx | All.
  private func showDevices(_ devices: [BridgeDevice]) {
    guard devices != shownDevices else { return }
    shownDevices = devices
    devicesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    if devices.isEmpty {
      let none = UILabel()
      none.text = "No other MIDI gear connected."
      none.font = .preferredFont(forTextStyle: .footnote)
      none.textColor = .secondaryLabel
      devicesStack.addArrangedSubview(none)
      return
    }
    let modes = BridgeMode.allCases
    for d in devices {
      let name = UILabel()
      name.text = d.name
      name.numberOfLines = 2
      name.font = .preferredFont(forTextStyle: .body)
      let names = UIStackView(arrangedSubviews: [name])
      names.axis = .vertical
      if let c = d.rigController {
        let mark = UILabel()
        mark.text = "In the rig: \(c.name)"
        mark.font = .preferredFont(forTextStyle: .caption1)
        mark.textColor = .secondaryLabel
        names.addArrangedSubview(mark)
      }
      let picker = UISegmentedControl(items: modes.map(\.title))
      picker.selectedSegmentIndex = modes.firstIndex(of: d.mode) ?? 0
      picker.accessibilityLabel = "What's passed for \(d.name)"
      picker.setContentHuggingPriority(.required, for: .horizontal)
      picker.setContentCompressionResistancePriority(.required, for: .horizontal)
      let device = d.name
      picker.addAction(UIAction { [weak self, weak picker] _ in
        guard let self, let picker, modes.indices.contains(picker.selectedSegmentIndex) else { return }
        self.hub.setMode(modes[picker.selectedSegmentIndex], for: device)
        self.refresh()
      }, for: .valueChanged)
      let row = UIStackView(arrangedSubviews: [names, picker])
      row.spacing = 12
      row.alignment = .center
      devicesStack.addArrangedSubview(row)
    }
  }

  @objc private func toggleTest() {
    testPanel.isHidden.toggle()
    testToggle.setTitle(testPanel.isHidden ? "Bridge test ▸" : "Bridge test ▾", for: .normal)
    shownChanges = -1
    refresh()
  }

  @objc private func runTest() { hub.runTest(); refresh() }
  @objc private func miniLabText() { hub.monitor.sayHello(); refresh() }
  @objc private func copyLog() { UIPasteboard.general.string = hub.monitor.text() }
  @objc private func clearLog() { hub.monitor.clear(); refresh() }

  @objc private func sendAsChanged() {
    (hub.bridge.layer as? CoreMIDILayer)?.sendsPacketLists = sendAs.selectedSegmentIndex == 1
    hub.monitor.log("sending with " + (sendAs.selectedSegmentIndex == 1 ? "packet lists (MIDISend)" : "event lists (MIDISendEventList)"))
  }

  private func tag(_ e: BridgeEndpoint) -> String {
    !e.hardware ? " (not bridged)" : e.isControllersPort ? " (pedal: Controllers)" : e.isPedal ? " (pedal)"
      : e.isThru ? " (thru: not bridged)" : ""
  }

  private func refresh() {
    guard isViewLoaded else { return }
    let b = hub.bridge
    showDevices(hub.devices)
    var s: String
    if !b.isRunning {
      s = "Starting…"
    } else if let st = b.status, !st.ok {
      s = "Couldn't open MIDI (OSStatus \(st.client), \(st.input), \(st.output)): the bridge can't work here."
    } else if b.status == nil {
      s = "Opening MIDI…"
    } else {
      let main = b.pedalMainDestinations, controllers = b.pedalControllerDestinations.filter(\.isControllersPort)
      if main.isEmpty {
        s = "The pedal isn't connected."
      } else {
        s = "The pedal: \(main.map(\.name).joined(separator: ", "))"
        s += controllers.isEmpty ? " (its controllers on that port too)." : "; its controllers on \(controllers.map(\.name).joined(separator: ", "))."
        if let rig = b.rig {
          s += rig.isEmpty ? " Its rig plays no controllers." : " Its rig plays: \(rig.map(\.name).joined(separator: ", "))."
        } else {
          s += " It hasn't said which controllers its rig plays."
        }
      }
    }
    summary.text = s
    guard !testPanel.isHidden else { return }
    let m = hub.monitor
    let changes = m.changes
    guard changes != shownChanges else { return }
    shownChanges = changes
    let conns = b.connections
    var p = "client: " + (b.status.map { $0.ok ? "made (OSStatus 0)" : "client \($0.client), in \($0.input), out \($0.output)" } ?? "not made")
    p += "\nsources:"
    for e in b.sources {
      let c = conns[e.id].map { $0 == 0 ? "listening" : "OSStatus \($0)" } ?? "—"
      p += "\n  \(e.name)\(tag(e)): \(c)"
    }
    p += "\ndestinations:"
    for e in b.destinations { p += "\n  \(e.name)\(tag(e))" }
    let replies = m.replies
    p += "\nanswers:" + (replies.isEmpty ? " none yet" : "")
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    for r in replies { p += "\n  \(f.string(from: r.time)) \(r.port): \(r.text)" }
    ports.text = p
    logView.text = m.lines.joined(separator: "\n")
    if !logView.text.isEmpty {
      logView.scrollRangeToVisible(NSRange(location: (logView.text as NSString).length - 1, length: 1))
    }
  }
}
