import Foundation
import WebKit

/// The rigs of the app and the plugin (apple/README.md, "Rigs"): files in the app's iCloud Drive
/// folder ("iCap'n" in Files), one a rig, `<its name>.json`, the editor's document as it writes
/// it. The page keeps none in its own storage: it's handed them all before it starts (`seed`,
/// `window.icapRigSeed`, read by native.js), sends each change here (`put`, `drop`, `index`),
/// and is told of changes made elsewhere (`icapRigsUpdate`): another device, the app while the
/// plugin's open, a file added or deleted in Files.
///
/// Without iCloud (signed out, or iCloud Drive off for the app) the rigs are in the app group's
/// folder, which the app and the plugin share, on this device only (not shown in Files).
///
/// A rig edited on two devices while one was offline comes back as iCloud's conflict: the newer
/// edit stays the rig, and each other version becomes a rig of its own, "<name> (from <device>)",
/// with an id of its own, so nothing anyone did is lost and either can be deleted.
///
/// Which rig was open last, and the order of the list (last opened first), are this app's or this
/// plugin's own (`UserDefaults`): a window's, not the rigs'.
final class RigFolder: NSObject, WKScriptMessageHandler {
    static let handlerName = "icapRigs"
    static let containerID = "iCloud.com.icapn.editor"
    static let groupID = "group.com.icapn.editor"
    private static let indexKey = "icapn-rigs"

    weak var webView: WKWebView?

    /// Where the rigs are, once `open` has found it; whether it's iCloud's.
    private(set) var folder: URL?
    private(set) var inCloud = false

    private struct Rig { var url: URL; var mtime: Date?; var text: String }

    private let queue = DispatchQueue(label: "icapn.rigs")
    private var rigs: [String: Rig] = [:]          // id -> its file (on `queue`)
    private var pending: [String: String] = [:]     // id -> text the page sent, not yet written
    private var flushQueued = false
    private var index: String                       // the page's {"current", "order"}
    private var timer: DispatchSourceTimer?
    private let defaults = UserDefaults.standard

    /// Runs `f` where the folder's state lives (a test's look, between steps).
    func onQueue<T>(_ f: () -> T) -> T { queue.sync(execute: f) }

    /// What tells the page of changes made elsewhere (the script's argument): the web view, or a test's.
    var push: ((String) -> Void)?

    /// `folder`: a test's (`apple/tests/main.swift`), else found by `open`.
    init(folder: URL? = nil) {
        index = UserDefaults.standard.string(forKey: Self.indexKey) ?? ""
        fixed = folder
        super.init()
    }

    private let fixed: URL?

    deinit { timer?.cancel() }

    // MARK: opening

    /// Finds the folder and reads every rig in it (off the main thread: the first look for
    /// iCloud's container can take a while), then calls `done` on the main thread. After that the
    /// folder's watched for changes made elsewhere while this lives.
    func open(_ done: @escaping () -> Void) {
        queue.async {
            self.findFolder()
            self.scan(push: false)
            self.watch()
            DispatchQueue.main.async(execute: done)
        }
    }

    private func findFolder() {
        let fm = FileManager.default
        if let fixed {
            folder = fixed
        } else if fm.ubiquityIdentityToken != nil, let c = fm.url(forUbiquityContainerIdentifier: Self.containerID) {
            folder = c.appendingPathComponent("Documents", isDirectory: true)
            inCloud = true
        } else if let g = fm.containerURL(forSecurityApplicationGroupIdentifier: Self.groupID) {
            folder = g.appendingPathComponent("Rigs", isDirectory: true)
        } else {
            // (no app group either: an unsigned build) this process's own, so at least it works
            folder = fm.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("Rigs", isDirectory: true)
        }
        if let folder { try? fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        NSLog("iCap'n rigs: %@ (%@)", folder?.path ?? "none", inCloud ? "iCloud" : "this device")
    }

    /// The script that hands the page the rigs as they are now: added before every load of the
    /// page (a reload too), so a page never starts from rigs older than these.
    var seed: WKUserScript {
        let source = queue.sync { () -> String in
            var all: [String: String] = [:]
            for (id, r) in rigs { all[id] = r.text }
            for (id, t) in pending { all[id] = t }
            let seed: [String: Any] = ["rigs": all, "index": indexWith(all.keys.map { $0 }), "cloud": inCloud]
            let json = (try? JSONSerialization.data(withJSONObject: seed)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            return "window.icapRigSeed = \(json);"
        }
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    /// The page's index with `ids` in it: its order kept, the rigs it doesn't name first (the
    /// newest file first: a rig from elsewhere is likely the one wanted), the gone ones out.
    private func indexWith(_ ids: [String]) -> String {
        var current = ""
        var order: [String] = []
        if let d = index.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            current = o["current"] as? String ?? ""
            order = (o["order"] as? [String]) ?? []
        }
        let have = Set(ids)
        order = order.filter { have.contains($0) }
        let named = Set(order)
        let fresh = ids.filter { !named.contains($0) }.sorted {
            (rigs[$0]?.mtime ?? .distantPast) > (rigs[$1]?.mtime ?? .distantPast)
        }
        if !have.contains(current) { current = "" }
        let o: [String: Any] = ["current": current, "order": fresh + order]
        return (try? JSONSerialization.data(withJSONObject: o)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    // MARK: the page's changes

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else { return }
        received(op, id: body["id"] as? String ?? "", text: body["text"] as? String ?? "")
    }

    /// The page's `op`: `put` a rig's text, `drop` a rig, its `index`.
    func received(_ op: String, id: String, text: String) {
        queue.async {
            switch op {
            case "put" where !id.isEmpty:
                self.pending[id] = text
                self.flushSoon()
            case "drop" where !id.isEmpty:
                self.pending[id] = nil
                if let r = self.rigs.removeValue(forKey: id) { self.coordinated(delete: r.url) }
            case "index":
                self.index = text
                self.defaults.set(text, forKey: Self.indexKey)
            default:
                break
            }
        }
    }

    /// The page writes on every edit: the files are written a moment after it stops.
    private func flushSoon() {
        if flushQueued { return }
        flushQueued = true
        queue.asyncAfter(deadline: .now() + 0.4) {
            self.flushQueued = false
            self.flush()
        }
    }

    func flush() {
        guard let folder else { return }
        let writes = pending
        pending = [:]
        for (id, text) in writes {
            let name = Self.fileName(for: text)
            var url: URL
            if let r = rigs[id] {
                url = r.url
                if url.deletingPathExtension().lastPathComponent != name {      // renamed: its file too
                    let to = unusedURL(name, in: folder, except: url)
                    if to != url, coordinated(move: url, to: to) { url = to }
                }
            } else {
                url = unusedURL(name, in: folder, except: nil)
            }
            if coordinated(write: text, to: url) {
                rigs[id] = Rig(url: url, mtime: Self.mtime(url), text: text)
            } else {
                pending[id] = pending[id] ?? text         // (tried again on the next change or scan)
            }
        }
    }

    /// A rig's file name: its name, as Files shows it (what a file name can't hold made "-").
    static func fileName(for text: String) -> String {
        var name = "Rig"
        if let d = text.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let n = o["name"] as? String {
            name = n
        }
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        if s.count > 100 { s = String(s.prefix(100)) }
        return s.isEmpty ? "Rig" : s
    }

    /// `<name>.json`, or `<name> 2.json` and so on when another rig has that name.
    private func unusedURL(_ name: String, in folder: URL, except: URL?) -> URL {
        let taken = Set(rigs.values.map { $0.url.lastPathComponent.lowercased() })
        var n = 1
        while true {
            let file = (n == 1 ? name : "\(name) \(n)") + ".json"
            let url = folder.appendingPathComponent(file)
            if url == except { return url }
            let onDisk = FileManager.default.fileExists(atPath: url.path)
            if !taken.contains(file.lowercased()) && !onDisk { return url }
            n += 1
        }
    }

    // MARK: changes made elsewhere

    private func watch() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.scan(push: true) }
        t.resume()
        timer = t
    }

    /// Reads what changed in the folder since the last look (a rig's file whose date moved, a
    /// new one, one gone), settles iCloud's conflicts, and tells the page (`push`).
    func scan(push: Bool) {
        guard let folder else { return }
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        var changed: [String: Any] = [:]               // id -> text, or NSNull: gone
        var seen = Set<String>()
        for file in names {
            let url = folder.appendingPathComponent(file)
            if inCloud, file.hasPrefix("."), file.hasSuffix(".icloud") {   // not here yet: fetch it
                try? fm.startDownloadingUbiquitousItem(at: url)
                continue
            }
            guard file.lowercased().hasSuffix(".json"), !file.hasPrefix(".") else { continue }
            if inCloud { settleConflicts(url, &changed, &seen) }
            let mtime = Self.mtime(url)
            if let (id, r) = rigs.first(where: { $0.value.url == url }), r.mtime == mtime {
                seen.insert(id)
                continue
            }
            guard let text = coordinatedRead(url), let rid = Self.rigID(text, url) else { continue }
            var id = rid
            if seen.contains(id) || (rigs[id] != nil && rigs[id]!.url != url) {
                id = Self.derivedID(url)                     // (a copy of another's file: Files)
            }
            seen.insert(id)
            if pending[id] != nil { continue }               // (the page's newer: it's written next)
            let was = rigs[id]
            rigs[id] = Rig(url: url, mtime: mtime, text: text)
            if was?.text != text { changed[id] = text }
        }
        for (id, r) in rigs where !seen.contains(id) && pending[id] == nil {
            if fm.fileExists(atPath: r.url.path) { continue }
            rigs[id] = nil
            changed[id] = NSNull()
        }
        if !pending.isEmpty { flush() }
        guard push, !changed.isEmpty else { return }
        let all = Array(rigs.keys) + pending.keys.filter { rigs[$0] == nil }
        let update: [String: Any] = ["rigs": changed, "index": indexWith(all)]
        guard let data = try? JSONSerialization.data(withJSONObject: update),
              let json = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let push = self.push { push(json); return }
            self.webView?.evaluateJavaScript("window.icapRigsUpdate && icapRigsUpdate(\(json)); 1")
        }
    }

    /// iCloud's other versions of a rig's file (edits on two devices, one offline): the newest
    /// stays the rig; each other becomes a rig of its own beside it.
    private func settleConflicts(_ url: URL, _ changed: inout [String: Any], _ seen: inout Set<String>) {
        guard let others = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !others.isEmpty,
              let current = NSFileVersion.currentVersionOfItem(at: url) else { return }
        let all = [current] + others
        let newest = all.max { ($0.modificationDate ?? .distantPast) < ($1.modificationDate ?? .distantPast) }!
        var copies: [(String, String)] = []
        for v in all where v != newest {
            guard let text = try? String(contentsOf: v.url, encoding: .utf8) else { continue }
            copies.append((text, v.localizedNameOfSavingComputer ?? "another device"))
        }
        if newest != current { _ = try? newest.replaceItem(at: url) }
        for v in others { v.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
        guard let folder else { return }
        for (text, from) in copies {
            guard let d = text.data(using: .utf8),
                  var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            let id = Self.newID()
            var editor = o["editor"] as? [String: Any] ?? [:]
            editor["id"] = id
            o["editor"] = editor
            o["name"] = "\(o["name"] as? String ?? "Rig") (from \(from))"
            guard let out = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]),
                  let t = String(data: out, encoding: .utf8) else { continue }
            let to = unusedURL(Self.fileName(for: t), in: folder, except: nil)
            if coordinated(write: t, to: to) {
                rigs[id] = Rig(url: to, mtime: Self.mtime(to), text: t)
                changed[id] = t
                seen.insert(id)
            }
        }
    }

    // MARK: files

    /// The rig's id (the editor's `editor.id`); a file with none (one put in the folder by hand)
    /// gets one from its name. Nil: not a rig.
    static func rigID(_ text: String, _ url: URL) -> String? {
        guard let d = text.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              (o["icapn"] as? Int) == 1 else { return nil }
        if let id = (o["editor"] as? [String: Any])?["id"] as? String, !id.isEmpty { return id }
        return derivedID(url)
    }

    static func derivedID(_ url: URL) -> String {
        var h: UInt64 = 0xcbf29ce484222325                 // FNV-1a of the file's name
        for b in url.lastPathComponent.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return "f" + String(h, radix: 16)
    }

    static func newID() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))
    }

    static func mtime(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func coordinatedRead(_ url: URL) -> String? {
        var text: String?
        var err: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &err) { u in
            text = try? String(contentsOf: u, encoding: .utf8)
        }
        return text
    }

    private func coordinated(write text: String, to url: URL) -> Bool {
        var ok = false
        var err: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
            ok = (try? text.write(to: u, atomically: true, encoding: .utf8)) != nil
        }
        if !ok { NSLog("iCap'n rigs: couldn't write %@: %@", url.lastPathComponent, err?.localizedDescription ?? "?") }
        return ok
    }

    private func coordinated(move from: URL, to: URL) -> Bool {
        var ok = false
        var err: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: from, options: .forMoving,
                                                         writingItemAt: to, options: .forReplacing, error: &err) { a, b in
            ok = (try? FileManager.default.moveItem(at: a, to: b)) != nil
        }
        return ok
    }

    private func coordinated(delete url: URL) {
        var err: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &err) { u in
            try? FileManager.default.removeItem(at: u)
        }
    }
}
