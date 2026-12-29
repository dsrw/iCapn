import Foundation
import WebKit

/// Serves the editor from the app's `site` folder at `icapn://app/...`, at the paths it has in
/// the repo (web/editor/app/, sim/web/), so its relative links and its `fetch`es of the
/// simulator's engine and the firmware work as they do from a server.
final class SiteSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "icapn"
    static let start = URL(string: "icapn://app/web/editor/app/index.html")!

    private let root: URL

    init(root: URL) {
        self.root = root.standardizedFileURL
    }

    /// The app's `site` folder: its own, or, in the plugin (an extension inside the app, which
    /// has no copy of its own), the app's around it.
    static var bundled: SiteSchemeHandler {
        let own = Bundle.main.resourceURL!.appendingPathComponent("site")
        var app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()   // (…/X.app/PlugIns/Y.appex)
        #if targetEnvironment(macCatalyst)
        app = app.deletingLastPathComponent().appendingPathComponent("Resources")             // (…/X.app/Contents/PlugIns/Y.appex)
        #endif
        let fm = FileManager.default
        let root = fm.fileExists(atPath: own.path) ? own : app.appendingPathComponent("site")
        return SiteSchemeHandler(root: root)
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        var path = url.path
        if path.isEmpty || path.hasSuffix("/") { path += "index.html" }
        let file = root.appendingPathComponent(String(path.drop(while: { $0 == "/" }))).standardizedFileURL
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else {
            let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "text/plain"])!
            task.didReceive(response)
            task.didReceive(Data("Not found".utf8))
            task.didFinish()
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": Self.mimeType(file.pathExtension),
            "Content-Length": String(data.count),
            "Cache-Control": "no-cache",
        ])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    static func mimeType(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json"
        case "wasm": return "application/wasm"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        default: return "application/octet-stream"
        }
    }
}
