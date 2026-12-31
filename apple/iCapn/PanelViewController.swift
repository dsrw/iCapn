import UIKit
import WebKit

/// The editor's panel (the pedal's screen and what's selected): its web view (which the page
/// opened and draws into) in a native container. A column beside the editor on an iPad or a
/// Mac (a hairline at its edge), the root of a sheet on an iPhone (the sheet's bar: what's
/// selected, and Done).
final class PanelViewController: UIViewController {
    var onClose: (() -> Void)?
    var onLayout: (() -> Void)?         // (its size changed: a sheet moved between its heights)

    private var webView: WKWebView?
    private let edge = UIView()
    /// A drag that starts on the page: the page's, never the sheet's (EditorViewController's
    /// `presentSheet` has the sheet's drags wait for it to fail). It takes no touch from the page.
    let pageDrag = UIPanGestureRecognizer()

    /// Whether it's in a sheet (Done in its bar; no edge).
    var closeShown = false {
        didSet { updateChrome() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.078, green: 0.012, blue: 0.114, alpha: 1)   // the editor's --panel (#14031d)
        overrideUserInterfaceStyle = .dark
        edge.translatesAutoresizingMaskIntoConstraints = false
        edge.backgroundColor = .separator
        view.addSubview(edge)
        NSLayoutConstraint.activate([
            edge.topAnchor.constraint(equalTo: view.topAnchor),
            edge.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            edge.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            edge.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.onClose?()
        })
        pageDrag.cancelsTouchesInView = false
        pageDrag.delaysTouchesBegan = false
        pageDrag.delaysTouchesEnded = false
        pageDrag.delegate = self
        view.addGestureRecognizer(pageDrag)
        updateChrome()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitNotch()
        onLayout?()
    }

    private func updateChrome() {
        guard isViewLoaded else { return }
        edge.isHidden = closeShown
    }

    func setWebView(_ web: WKWebView?) {
        webView?.removeFromSuperview()
        webView = web
        guard let web else { return }
        loadViewIfNeeded()
        web.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(web, belowSubview: edge)
        // The page scrolls inside itself (its .right); the web view's own scroll view never does. Left
        // to adjust for the sheet's bar, it took the bar's height as an inset and scrolled by it: the
        // end cut off, then the page's top out of reach. So: no inset, and the web view between the bars,
        // and clear of the notch at its side (`obstructedSides`: the panel's color under it).
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        let leading = web.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        let trailing = web.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        (webLeading, webTrailing) = (leading, trailing)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            leading, trailing,
        ])
        fitNotch()
        NotificationCenter.default.removeObserver(self, name: .icapTurned, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(fitNotch), name: .icapTurned, object: nil)
    }

    private var webLeading: NSLayoutConstraint?
    private var webTrailing: NSLayoutConstraint?

    @objc private func fitNotch() {
        guard let webLeading, let webTrailing else { return }
        let n = obstructedSides(view.safeAreaInsets, of: view)
        if webLeading.constant != n.left { webLeading.constant = n.left }
        if webTrailing.constant != -n.right { webTrailing.constant = -n.right }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        fitNotch()
    }

}

extension PanelViewController: UIGestureRecognizerDelegate {
    /// Alongside the page's own (its scrolling), never instead of it.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other.view?.isDescendant(of: view) ?? false
    }
}
