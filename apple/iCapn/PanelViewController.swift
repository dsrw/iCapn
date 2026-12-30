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

    /// Whether it's in a sheet (Done in its bar; no edge).
    var closeShown = false {
        didSet { updateChrome() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.09, green: 0.094, blue: 0.106, alpha: 1)   // the editor's --panel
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
        updateChrome()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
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
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }
}
