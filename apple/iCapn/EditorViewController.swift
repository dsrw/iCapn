import UIKit
import UniformTypeIdentifiers
import WebKit

/// The editor: its page in a web view (what you have: groups, gear, the pedal), with a native
/// toolbar for what the page's own top bar did (the rig menu, Undo, Redo, Connect, Select or
/// Play, + Group / + Gear, the panel), and its right side (the pedal's screen and what's
/// selected) in a web view of its own in a native panel: a column that slides in beside it on
/// an iPad or a Mac, a sheet on an iPhone. The page opens that second web view itself
/// (`window.open`) and draws the panel into it, so it's still one editor (native.js).
final class EditorViewController: UIViewController, WKUIDelegate, WKNavigationDelegate,
                                  WKScriptMessageHandler, UIDocumentPickerDelegate,
                                  UIAdaptivePresentationControllerDelegate, UIGestureRecognizerDelegate {
    static let appHandlerName = "icapApp"

    private var webView: WKWebView!
    private let midi = MIDIBridge()
    private let panel = PanelViewController()
    /// A drag that starts on the gear panel (the editor's page): the page's, never the detail panel's
    /// sheet's, even as it crosses onto the sheet (`presentSheet` has the sheet's drags wait for it to
    /// fail). It takes no touch from the page.
    private let gearDrag = UIPanGestureRecognizer()
    private var state = EditorState()
    private var panelShown = true                        // (a wide window's column)
    private var panelTrailing: NSLayoutConstraint!
    private var panelWidth: NSLayoutConstraint!
    private var sheet: UINavigationController?
    private var below: CGFloat = -1                     // what the page was last told is covered (--below)
    private let rigs = RigFolder()
    private var baseScripts: [WKUserScript] = []
    private static let modeSymbol = UIImage.SymbolConfiguration(pointSize: 21, weight: .regular)
    private let modeControl = UISegmentedControl(items: [
        UIImage(systemName: "cursorarrow", withConfiguration: modeSymbol)!,
        UIImage(systemName: "hand.point.up.left", withConfiguration: modeSymbol)!,   // (Select, Play: the web toolbar's pointing finger; hand.raised read as "stop")
    ])
    /// Select / Play in the bars: the control larger than a bar's own (its icons too), in a holder of
    /// the bar's size, so the bar doesn't grow; on a phone's toolbar it sits lower, into the room above
    /// the home indicator (`modeDrop`).
    private lazy var modeHolder: UIView = {
        let holder = OverhangView(frame: CGRect(x: 0, y: 0, width: 112, height: 32))
        holder.clipsToBounds = false
        modeControl.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(modeControl)
        modeDrop = modeControl.centerYAnchor.constraint(equalTo: holder.centerYAnchor)
        NSLayoutConstraint.activate([
            holder.widthAnchor.constraint(equalToConstant: 112), holder.heightAnchor.constraint(equalToConstant: 32),
            modeControl.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            modeControl.widthAnchor.constraint(equalToConstant: 112),
            modeControl.heightAnchor.constraint(equalToConstant: 40),
            modeDrop!,
        ])
        return holder
    }()
    private var modeDrop: NSLayoutConstraint?

    private var compact: Bool { traitCollection.horizontalSizeClass == .compact }

    // MARK: setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black   // the editor's --bg
        NotificationCenter.default.addObserver(self, selector: #selector(tellTextSize),
                                               name: UIContentSizeCategory.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(tellNotch), name: .icapTurned, object: nil)
        overrideUserInterfaceStyle = .dark

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(SiteSchemeHandler.bundled, forURLScheme: SiteSchemeHandler.scheme)
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let content = config.userContentController
        content.add(WeakHandler(self), name: Self.appHandlerName)
        content.add(WeakHandler(midi), name: MIDIBridge.handlerName)
        content.add(WeakHandler(rigs), name: RigFolder.handlerName)
        baseScripts.append(WKUserScript(source: Self.nativeFlag, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let url = Bundle.main.url(forResource: "midi-shim", withExtension: "js"),
           let shim = try? String(contentsOf: url, encoding: .utf8) {
            baseScripts.append(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = self
        webView.navigationDelegate = self
        gearDrag.cancelsTouchesInView = false
        gearDrag.delaysTouchesBegan = false
        gearDrag.delaysTouchesEnded = false
        gearDrag.delegate = self
        webView.addGestureRecognizer(gearDrag)
        webView.isOpaque = false
        webView.backgroundColor = view.backgroundColor
        webView.scrollView.backgroundColor = view.backgroundColor
        webView.allowsLinkPreview = false
        // The page scrolls inside itself (its left); the web view's own scroll view never does. Left to
        // adjust for the bars it took them as insets and scrolled by them too, two scrolls in one (the
        // page leaves room at its end for what covers it: `tellBelow`).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        #if DEBUG
        if #available(iOS 16.4, macCatalyst 16.4, *) { webView.isInspectable = true }
        #endif
        midi.webView = webView
        rigs.webView = webView
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        addChild(panel)
        panel.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel.view)
        panel.didMove(toParent: self)
        panel.onClose = { [weak self] in self?.setPanel(shown: false) }
        panel.onLayout = { [weak self] in self?.tellBelow() }

        let guide = view.safeAreaLayoutGuide
        panelWidth = panel.view.widthAnchor.constraint(equalToConstant: Self.panelWidth)
        panelTrailing = panel.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: guide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: panel.view.leadingAnchor),
            panel.view.topAnchor.constraint(equalTo: guide.topAnchor),
            panel.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            panelWidth, panelTrailing,
        ])
        let alone = webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)   // (the panel in a sheet)
        alone.priority = .defaultLow
        alone.isActive = true

        modeControl.selectedSegmentIndex = 0
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        modeControl.setContentHuggingPriority(.required, for: .horizontal)

        layOutPanel(animated: false)
        updateBars()
        rigs.open { [weak self] in                 // (the rigs read first: the page starts with them)
            guard let self else { return }
            self.installScripts()
            self.webView.load(URLRequest(url: Self.startURL))
        }
    }

    /// The page's scripts, the rigs' as they are now among them (RigFolder.seed): before every load.
    private func installScripts() {
        let content = webView.configuration.userContentController
        content.removeAllUserScripts()
        for s in baseScripts + [rigs.seed] { content.addUserScript(s) }
    }

    static var panelWidth: CGFloat {
        #if targetEnvironment(macCatalyst)
        return 420
        #else
        return 380
        #endif
    }

    /// The page's URL: the bundled editor, or (a debug build) a server's, from the
    /// `ICAPN_EDITOR_URL` environment variable (e.g. https://host:8767/web/editor/app/).
    static var startURL: URL {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["ICAPN_EDITOR_URL"], let u = URL(string: s) { return u }
        #endif
        return SiteSchemeHandler.start
    }

    /// What tells the page it's in the app (native.js): the panel goes into a window of its own,
    /// and the page's top bar gives way to the app's.
    private static let nativeFlag = """
    window.icapNative = { platform: \(platformName.debugDescription), compact: false, post: (m) => window.webkit.messageHandlers.icapApp.postMessage(m) };
    """

    private static var platformName: String {
        #if targetEnvironment(macCatalyst)
        return "mac"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    // MARK: the page's messages

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String, let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        switch type {
        case "state":
            guard let s = try? JSONDecoder().decode(EditorState.self, from: data) else { return }
            let was = state
            state = s
            if s != was { stateChanged(from: was) }
        case "log":
            #if DEBUG
            FileHandle.standardError.write(Data("[page] \(obj["text"] as? String ?? "")\n".utf8))
            #endif
        case "export":
            export(name: obj["name"] as? String ?? "rig.json", text: obj["text"] as? String ?? "")
        default:
            break
        }
    }

    private func stateChanged(from was: EditorState) {
        showNotice()
        updateBars()
        panel.title = state.title.isEmpty ? "Panel" : state.title
        if compact {
            if state.panelOpen && sheet == nil { presentSheet() }
            if !state.panelOpen && sheet != nil { dismissSheet() }
        }
    }

    // MARK: what the page says

    private var noticeShown = 0                 // the last notice shown (its id)
    private var pill: NoticePill?

    /// The page's notice, the iOS way: something that went wrong an alert (its button, Delete,
    /// beside Cancel; else OK), a status a pill above the toolbar for a moment (its Undo on it).
    private func showNotice() {
        guard let n = state.notice else {
            pill?.hide()                         // (the page's time for it is up)
            pill = nil
            return
        }
        if pill != nil && pill?.id != n.id { pill?.hide(); pill = nil }
        guard n.id != noticeShown else { return }
        noticeShown = n.id
        let id = String(n.id)
        if n.error {
            let (title, message) = Self.split(n.text)
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            if n.action.isEmpty {
                alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.perform("notice_done", id) })
            } else {
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.perform("notice_done", id) })
                alert.addAction(UIAlertAction(title: n.action, style: n.action == "Delete" ? .destructive : .default) { [weak self] _ in
                    self?.perform("notice_act", id)
                })
            }
            var top: UIViewController = self
            while let p = top.presentedViewController, !p.isBeingDismissed { top = p }
            if top is UIAlertController {             // (one up already: this one's newer)
                let under = top.presentingViewController ?? self
                top.dismiss(animated: false) { under.present(alert, animated: true) }
            } else {
                top.present(alert, animated: true)
            }
        } else if let window = view.window {
            let p = NoticePill(id: n.id, text: n.text, action: n.action,
                               act: { [weak self] in self?.perform("notice_act", id) },
                               closed: { [weak self] in self?.perform("notice_done", id) })
            pill = p
            p.show(in: window, above: barsBelow(in: window))
        }
    }

    /// The room at the window's bottom the notice pill sits above: the toolbar where it shows (a
    /// phone), else the safe area's (the home indicator).
    private func barsBelow(in window: UIWindow) -> CGFloat {
        if let nav = navigationController, !nav.isToolbarHidden, nav.toolbar.window === window,
           !nav.toolbar.isHidden {
            return max(window.bounds.maxY - nav.toolbar.convert(nav.toolbar.bounds, to: window).minY,
                       window.safeAreaInsets.bottom)
        }
        return window.safeAreaInsets.bottom
    }

    /// An alert's title and message from the page's words: the first sentence, and the rest.
    private static func split(_ text: String) -> (String, String?) {
        if let r = text.range(of: ". "), r.upperBound < text.endIndex {
            return (String(text[..<r.lowerBound]) + ".", String(text[r.upperBound...]))
        }
        return (text, nil)
    }

    /// Something for the page to do (main/native_app.nim `icap_app_do`).
    private func perform(_ action: String, _ arg: String = "") {
        let js = "window.icap_app_do && icap_app_do(\(action.debugDescription), \(Self.jsString(arg)))"
        webView.evaluateJavaScript(js)
    }

    private static func jsString(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s]),
              let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }

    // MARK: the panel

    /// The page's `window.open`: the panel's own web view, into the native panel.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let panelView = WKWebView(frame: .zero, configuration: configuration)
        panelView.uiDelegate = self
        panelView.isOpaque = false
        panelView.backgroundColor = view.backgroundColor
        panelView.scrollView.backgroundColor = view.backgroundColor
        panelView.allowsLinkPreview = false
        #if DEBUG
        if #available(iOS 16.4, macCatalyst 16.4, *) { panelView.isInspectable = true }
        #endif
        panel.setWebView(panelView)
        return panelView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView !== self.webView { panel.setWebView(nil) }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.horizontalSizeClass != traitCollection.horizontalSizeClass {
            layOutPanel(animated: false)
            updateBars()
            tellCompact()
        }
    }

    /// Whether the panel's a sheet (the page opens it at a selection, as its own did over the
    /// pedal in a narrow window).
    private func tellCompact() {
        webView.evaluateJavaScript("window.icapNative && (icapNative.compact = \(compact)); window.icap_app_redraw && icap_app_redraw()")
    }

    /// The page's text: a size up from the web's (`baseTextSize`), following iOS's text size (Settings >
    /// Display & Brightness > Text Size, and Control Center's), kept between `textSizes`. The text only:
    /// the layout reflows round it (native.js `icapTextSize`). (A Mac's as the page has it.)
    static let baseTextSize: CGFloat = 115
    static let textSizes: ClosedRange<CGFloat> = 85...200

    @objc private func tellTextSize() {
        #if !targetEnvironment(macCatalyst)
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: Self.baseTextSize).rounded()
        let pct = min(max(scaled, Self.textSizes.lowerBound), Self.textSizes.upperBound)
        webView.evaluateJavaScript("window.icapTextSize && icapTextSize(\(Int(pct))); 1")
        #endif
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        notch = (-1, -1)
        tellNotch()
        tellCompact()
        tellTextSize()
        below = -1
        tellBelow()
        #if DEBUG
        // A script to run in the page once it's up (testing on a simulator:
        // SIMCTL_CHILD_ICAPN_TEST_SCRIPT=... xcrun simctl launch ...).
        if let js = ProcessInfo.processInfo.environment["ICAPN_TEST_SCRIPT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { webView.evaluateJavaScript(js) }
        }
        // ...and a picture of the window a few seconds later (ICAPN_SNAPSHOT=file.png).
        if let path = ProcessInfo.processInfo.environment["ICAPN_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let window = self?.view.window else { return }
                let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                try? image.pngData()?.write(to: URL(fileURLWithPath: path))
            }
        }
        #endif
    }

    /// A wide window: the panel's a column at the right (in or out); a narrow one: a sheet,
    /// up while the page says it's open.
    private func layOutPanel(animated: Bool) {
        if compact {
            if panel.parent === self || panel.parent == nil {
                panelWidth.constant = 0
                panelTrailing.constant = 0
            }
            if state.panelOpen && sheet == nil { presentSheet() }
        } else {
            if sheet != nil { dismissSheet(keepPanel: true) }
            if panel.parent !== self { reattachPanel() }
            panelWidth.constant = Self.panelWidth
            panelTrailing.constant = panelShown ? 0 : Self.panelWidth
            panel.closeShown = false
        }
        if animated {
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.view.layoutIfNeeded()
            }
        } else {
            view.layoutIfNeeded()
        }
    }

    private func reattachPanel() {
        panel.willMove(toParent: nil)
        panel.view.removeFromSuperview()
        panel.removeFromParent()
        addChild(panel)
        panel.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel.view)
        panel.didMove(toParent: self)
        let guide = view.safeAreaLayoutGuide
        panelWidth = panel.view.widthAnchor.constraint(equalToConstant: Self.panelWidth)
        panelTrailing = panel.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        NSLayoutConstraint.activate([
            webView.trailingAnchor.constraint(equalTo: panel.view.leadingAnchor),
            panel.view.topAnchor.constraint(equalTo: guide.topAnchor),
            panel.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            panelWidth, panelTrailing,
        ])
    }

    private func setPanel(shown: Bool) {
        if compact {
            perform("panel", shown ? "1" : "0")
            return
        }
        panelShown = shown
        layOutPanel(animated: true)
        updateBars()
    }

    private func presentSheet() {
        panel.willMove(toParent: nil)
        panel.view.removeFromSuperview()
        panel.removeFromParent()
        panel.view.translatesAutoresizingMaskIntoConstraints = true
        panel.closeShown = true
        let nav = UINavigationController(rootViewController: panel)
        nav.overrideUserInterfaceStyle = .dark
        nav.presentationController?.delegate = self
        if let s = nav.sheetPresentationController {
            s.detents = [.medium(), .large()]
            s.prefersGrabberVisible = true
            s.largestUndimmedDetentIdentifier = .medium     // the pedal stays usable under it
            s.prefersScrollingExpandsWhenScrolledToEdge = false
        }
        sheet = nav
        present(nav, animated: true) { [weak self, weak nav] in
            guard let self, let nav else { return }
            // The sheet moves (its heights, down to close) from its bar and grabber only: a drag that
            // starts on its page is the page's (a scroll, the screen turning the encoder), and one that
            // starts on the gear panel stays the gear panel's when it crosses onto the sheet. (Every pan
            // from the sheet up to the window: the sheet's own aren't all on its container.)
            var at: UIView? = nav.view
            while let v = at {
                for g in v.gestureRecognizers ?? [] where g is UIPanGestureRecognizer && g !== self.panel.pageDrag && g !== self.gearDrag {
                    g.require(toFail: self.panel.pageDrag)
                    g.require(toFail: self.gearDrag)
                }
                at = v.superview
            }
            self.tellBelow()
        }
    }

    private func dismissSheet(keepPanel: Bool = false) {
        guard let nav = sheet else { return }
        sheet = nil
        nav.dismiss(animated: !keepPanel)
        tellBelow()
    }

    /// What covers the bottom of the page: the bars (the safe area's bottom: a phone's toolbar, the
    /// home indicator) and the panel's sheet while it's up. The page leaves as much room at the end of
    /// its left (app.css `--below`), so everything scrolls into sight above them: the Maps and keyboard
    /// convention. Room added moves nothing; taken away, what's near the end settles down.
    private func tellBelow() {
        guard isViewLoaded, webView != nil else { return }
        var covered = view.safeAreaInsets.bottom
        if let nav = sheet, nav.view.window != nil {
            let top = nav.view.convert(nav.view.bounds, to: view).minY
            covered = max(covered, view.bounds.maxY - top)
        }
        covered = max(0, covered.rounded())
        guard covered != below else { return }
        below = covered
        webView.evaluateJavaScript("window.icapBelow && icapBelow(\(Int(covered))); 1")
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        tellBelow()
        tellNotch()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        tellNotch()
    }

    private var notch = (left: CGFloat(-1), right: CGFloat(-1))

    /// The page's sides kept clear of the notch (app.css `--notch-l` / `--notch-r`): the web view's safe
    /// area at the side it's on only (`obstructedSides`), not the same again at the other.
    @objc private func tellNotch() {
        guard isViewLoaded, webView != nil else { return }
        let n = obstructedSides(webView.safeAreaInsets, of: view)
        let now = (left: n.left.rounded(), right: n.right.rounded())
        guard now != notch else { return }
        notch = now
        webView.evaluateJavaScript("window.icapNotch && icapNotch(\(Int(now.left)), \(Int(now.right))); 1")
    }

    /// The gear panel's drag goes alongside the page's own (its scrolling), never instead of it.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        g === gearDrag
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        // Swiped down: the page's panel closes too.
        sheet = nil
        perform("panel", "0")
        tellBelow()
    }

    // MARK: the bars

    private func updateBars() {
        navigationItem.titleView = rigButton()
        modeControl.selectedSegmentIndex = state.mode == "play" ? 1 : 0
        modeControl.isEnabled = true

        let undo = UIBarButtonItem(image: UIImage(systemName: "arrow.uturn.backward"), style: .plain,
                                   target: self, action: #selector(undoTapped))
        undo.isEnabled = state.canUndo
        undo.accessibilityLabel = "Undo"
        let redo = UIBarButtonItem(image: UIImage(systemName: "arrow.uturn.forward"), style: .plain,
                                   target: self, action: #selector(redoTapped))
        redo.isEnabled = state.canRedo
        redo.accessibilityLabel = "Redo"
        _ = modeHolder
        modeDrop?.constant = compact ? 6 : 0
        let mode = UIBarButtonItem(customView: modeHolder)
        let add = UIBarButtonItem(systemItem: .add, primaryAction: nil, menu: UIMenu(children: [
            UIAction(title: "Group", image: UIImage(systemName: "square.stack")) { [weak self] _ in self?.perform("add_group") },
            UIAction(title: "Gear", image: UIImage(systemName: "pianokeys")) { [weak self] _ in self?.perform("add_gear") },
        ]))
        add.accessibilityLabel = "Add"
        add.isEnabled = !state.busy
        // Picking (the page's banner): its words over the title, Cancel (or Done) for the + menu, and a +
        // that makes what the pick wants (new gear for a step, a new group), if it takes one.
        navigationItem.prompt = state.pick.isEmpty ? nil : state.pick
        var adds = [add]
        if !state.pick.isEmpty {
            let end = UIBarButtonItem(title: state.pickEnd, primaryAction: UIAction { [weak self] _ in self?.perform("end_pick") })
            end.style = .done
            adds = [end]
            if !state.pickAdd.isEmpty {
                let what = state.pickAdd
                let plus = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
                    self?.perform(what == "group" ? "add_group" : "add_gear")
                })
                plus.accessibilityLabel = what == "group" ? "New group" : "New gear"
                adds = [plus, end]
            }
        }
        // The panel's icon is where it comes from: a column at the right, or (a phone) a sheet from below.
        let panelIcon = compact ? "rectangle.bottomhalf.inset.filled" : "sidebar.right"
        let panelButton = UIBarButtonItem(image: UIImage(systemName: panelIcon), style: .plain,
                                          target: self, action: #selector(panelTapped))
        panelButton.accessibilityLabel = "Panel"
        let connect = connectItem()
        var problems: UIBarButtonItem? = nil
        if !state.problems.isEmpty {
            let item = UIBarButtonItem(title: "⚠ \(state.problems.count)", image: nil, primaryAction: nil, menu: problemsMenu())
            item.tintColor = .systemYellow
            problems = item
        }

        if compact {
            navigationItem.leftBarButtonItems = [connect]
            navigationItem.rightBarButtonItems = [panelButton] + (problems.map { [$0] } ?? [])
            let flex = UIBarButtonItem(systemItem: .flexibleSpace)
            toolbarItems = [undo, redo, flex, mode, flex] + adds
            navigationController?.setToolbarHidden(false, animated: false)
        } else {
            navigationItem.leftBarButtonItems = [undo, redo]
            navigationItem.rightBarButtonItems = [panelButton] + adds.reversed() + [mode, connect] + (problems.map { [$0] } ?? [])
            toolbarItems = nil
            navigationController?.setToolbarHidden(true, animated: false)
        }
    }

    private func rigButton() -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = state.rig.isEmpty ? "iCap'n" : state.rig
        config.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        config.imagePlacement = .trailing
        config.imagePadding = 5
        config.baseForegroundColor = .label
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
            var a = a
            a.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
            return a
        }
        let button = UIButton(configuration: config)
        button.menu = rigMenu()
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = "Rig: \(state.rig)"
        return button
    }

    private func rigMenu() -> UIMenu {
        let rigs = state.rigs.map { r in
            UIAction(title: r.name, subtitle: r.tag.isEmpty ? nil : r.tag,
                     state: !r.id.isEmpty && r.id == state.rigId ? .on : .off) { [weak self] _ in
                if r.id.isEmpty { self?.perform("pedal_rig", String(r.serial)) } else { self?.perform("rig", r.id) }
            }
        }
        let onPedal = state.rigs.first { $0.id == state.rigId }?.onPedal ?? false
        var rigActions: [UIMenuElement] = [
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.rename() },
            UIAction(title: "New rig", image: UIImage(systemName: "plus")) { [weak self] _ in self?.perform("new_rig") },
            UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in self?.perform("duplicate") },
            UIAction(title: "Delete this rig", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.confirmDelete() },
        ]
        if onPedal {                    // (the pedal keeps it too: room made there, kept here)
            rigActions.insert(UIAction(title: "Remove from pedal", image: UIImage(systemName: "minus.circle")) { [weak self] _ in
                self?.perform("remove_from_pedal")
            }, at: 3)
        }
        let examples = state.examples.enumerated().map { k, name in
            UIAction(title: name) { [weak self] _ in self?.perform("example", String(k)) }
        }
        return UIMenu(children: [
            UIMenu(title: "Your rigs", options: .displayInline, children: rigs),
            UIMenu(options: .displayInline, children: rigActions),
            UIMenu(title: "Examples", image: UIImage(systemName: "doc.on.doc"), children: examples),
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Open a file…", image: UIImage(systemName: "folder")) { [weak self] _ in self?.perform("open_file") },
                UIAction(title: "Save as a file…", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.perform("export") },
            ]),
        ])
    }

    private func problemsMenu() -> UIMenu {
        // Errors first (the page sends them so), marked as the page marks them: the rig can't run.
        let cantRun = state.problems.contains { $0.blocks == true }
        return UIMenu(title: cantRun ? "This rig can't run: the pedal runs the last version that could"
                                     : "What won't reach the pedal",
                      children: state.problems.enumerated().map { k, p in
            UIAction(title: p.label, subtitle: p.text, attributes: p.blocks == true ? .destructive : []) { [weak self] _ in
                self?.perform("problem", String(k))
            }
        })
    }

    private func connectItem() -> UIBarButtonItem {
        switch state.pedal {
        case "connected", "lost", "firmware":
            let title = state.pedal == "lost" ? "Looking…" : state.pedal == "firmware" ? "Needs an update" : "Connected"
            var actions: [UIMenuElement] = []
            if state.pedal == "firmware" {
                actions.append(UIAction(title: "Update the pedal…", image: UIImage(systemName: "arrow.down.circle")) { [weak self] _ in
                    self?.perform("update")
                })
            }
            actions.append(UIAction(title: state.pedal == "lost" ? "Use the simulator" : "Disconnect",
                                    image: UIImage(systemName: "cable.connector.slash")) { [weak self] _ in
                self?.perform("disconnect")
            })
            let item = UIBarButtonItem(title: title, image: nil, primaryAction: nil, menu: UIMenu(children: actions))
            item.tintColor = state.pedal == "connected" ? .systemGreen : .systemYellow
            return item
        default:
            let item = UIBarButtonItem(title: state.pedal == "connecting" ? "Connecting…" : "Connect", style: .plain,
                                       target: self, action: #selector(connectTapped))
            item.isEnabled = state.pedal != "connecting" && state.unavailable.isEmpty
            return item
        }
    }

    // MARK: actions

    @objc private func undoTapped() { perform("undo") }
    @objc private func redoTapped() { perform("redo") }
    @objc private func connectTapped() { perform("connect") }
    @objc private func modeChanged() { perform(modeControl.selectedSegmentIndex == 0 ? "select_mode" : "play_mode") }

    @objc private func panelTapped() {
        if compact { perform("panel", state.panelOpen ? "0" : "1") }
        else { setPanel(shown: !panelShown) }
    }

    private func rename() {
        let alert = UIAlertController(title: "Rename the rig", message: nil, preferredStyle: .alert)
        alert.addTextField { [state] f in
            f.text = state.rig
            f.clearButtonMode = .whileEditing
            f.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self, weak alert] _ in
            self?.perform("rename", alert?.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }

    private func confirmDelete() {
        let onPedal = state.rigs.first { $0.id == state.rigId }?.onPedal ?? false
        let alert = UIAlertController(title: "Delete \u{201C}\(state.rig)\u{201D}?",
                                      message: onPedal ? "From this device and the pedal. Undo brings it back while the app's open."
                                                       : "Undo brings it back while the app's open.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in self?.perform("delete_rig") })
        present(alert, animated: true)
    }

    private func export(name: String, text: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { return }
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = self
        (presentedViewController ?? self).present(picker, animated: true)
    }

    // MARK: navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Links out of the editor (help, the shop) open in the browser.
        if let url = action.request.url, let scheme = url.scheme, scheme == "http" || scheme == "https",
           action.navigationType == .linkActivated, webView.url?.scheme == SiteSchemeHandler.scheme {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        installScripts()
        webView.reload()
    }
}

/// Of a view's safe area at its sides, the part something is in: a phone on its side reports the
/// notch's inset at both sides (to keep things centered), but only the side the notch is at is covered:
/// the left when it's turned with its top to the left (`.landscapeRight`), the right the other way.
/// Upright, or on an iPad or a Mac, the insets as they are (at the sides, none).
func obstructedSides(_ insets: UIEdgeInsets, of view: UIView) -> (left: CGFloat, right: CGFloat) {
    switch view.window?.windowScene?.interfaceOrientation {
    case .landscapeRight: return (insets.left, 0)
    case .landscapeLeft: return (0, insets.right)
    default: return (insets.left, insets.right)
    }
}

/// A view whose subviews may hang outside it (the mode control, larger than the bar): a touch on the
/// part outside still reaches them.
private final class OverhangView: UIView {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        subviews.contains { !$0.isHidden && $0.frame.contains(point) } || super.point(inside: point, with: event)
    }
}
