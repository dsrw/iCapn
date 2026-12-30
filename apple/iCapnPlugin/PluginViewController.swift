// The "iCap'n" plugin's AUv3 extension (apple/PLUGIN.md): its principal class, which makes the
// audio unit (EngineKit's IcapAudioUnit: the firmware, native) and is its window: the editor.
//
// The editor is the web editor as a browser shows it (its own top bar; a short window's layout
// in a plugin's few hundred points), made only while the window's open: a closed window costs
// nothing but the engine. It reaches MIDI as the app's does (MIDIBridge, midi-shim.js), with
// one port more, the plugin's engine, named as a pedal is. So the editor connects to a pedal
// plugged in if there is one (CoreMIDI's ports come first), else to the plugin's engine, and
// edits whichever it connected to as it would any pedal: syncing, mirroring its screen, Play.

import AudioToolbox
import CoreAudioKit
import EngineKit
import UIKit
import WebKit

@objc(PluginViewController)
public final class PluginViewController: AUViewController, AUAudioUnitFactory, WKNavigationDelegate {
  /// The engine's port, as the editor sees it (pedal.js finds pedals by "iCap'n").
  static let portName = "iCap'n plugin"

  private var webView: WKWebView?
  private let midi = MIDIBridge()
  private let rigs = RigFolder()
  private var baseScripts: [WKUserScript] = []
  private var listening: Int?

  public func createAudioUnit(with desc: AudioComponentDescription) throws -> AUAudioUnit {
    try IcapAudioUnit(componentDescription: desc, options: [])
  }

  public override func loadView() {
    let root = UIView()
    root.backgroundColor = UIColor(red: 0.067, green: 0.071, blue: 0.082, alpha: 1)   // the editor's --bg
    view = root
    preferredContentSize = CGSize(width: 800, height: 300)
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    overrideUserInterfaceStyle = .dark
    let engine = IcapEngine.shared
    midi.local = (name: Self.portName, send: { engine.midiIn($0) })
    listening = engine.listen { [weak midi] m in midi?.localReceived(m) }

    let config = WKWebViewConfiguration()
    config.setURLSchemeHandler(SiteSchemeHandler.bundled, forURLScheme: SiteSchemeHandler.scheme)
    let content = config.userContentController
    content.add(WeakHandler(midi), name: MIDIBridge.handlerName)
    content.add(WeakHandler(rigs), name: RigFolder.handlerName)
    baseScripts.append(WKUserScript(source: "window.icapPlugin = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    if let url = Bundle.main.url(forResource: "midi-shim", withExtension: "js"),
       let shim = try? String(contentsOf: url, encoding: .utf8) {
      baseScripts.append(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    let web = WKWebView(frame: .zero, configuration: config)
    web.isOpaque = false
    web.backgroundColor = view.backgroundColor
    web.scrollView.backgroundColor = view.backgroundColor
    web.allowsLinkPreview = false
    #if DEBUG
    if #available(iOS 16.4, macCatalyst 16.4, *) { web.isInspectable = true }
    #endif
    midi.webView = web
    rigs.webView = web
    web.navigationDelegate = self
    web.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(web)
    NSLayoutConstraint.activate([
      web.topAnchor.constraint(equalTo: view.topAnchor),
      web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
    ])
    webView = web
    rigs.open { [weak self] in                    // (the rigs read first: the page starts with them)
      guard let self, let web = self.webView else { return }
      self.installScripts()
      web.load(URLRequest(url: SiteSchemeHandler.start))
    }
  }

  /// The page's scripts, the rigs' as they are now among them (RigFolder.seed): before every load.
  private func installScripts() {
    guard let content = webView?.configuration.userContentController else { return }
    content.removeAllUserScripts()
    for s in baseScripts + [rigs.seed] { content.addUserScript(s) }
  }

  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    installScripts()
    webView.reload()
  }

  deinit {
    if let listening { IcapEngine.shared.unlisten(listening) }
  }
}
