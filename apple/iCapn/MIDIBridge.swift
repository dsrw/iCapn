import CoreMIDI
import Foundation
import WebKit

/// Web MIDI for the editor, on CoreMIDI: WKWebView has no `navigator.requestMIDIAccess`, so
/// `midi-shim.js` gives the page one (the part `pedal.js` uses: ports by name, `send`,
/// `onmidimessage`, `onstatechange`) and talks to this. Every source is listened to, a
/// whole message at a time (SysEx put back together across packets, as Web MIDI delivers it);
/// what comes in reaches the page in batches, one script call per run of the main queue.
///
/// In the plugin (apple/PLUGIN.md) it also offers a port of the process's own, the plugin's
/// engine (`local`): listed after CoreMIDI's, so a pedal plugged in is the one the editor finds
/// first; what the page sends it goes to `local.send`, and what the engine says comes in through
/// `localReceived`.
final class MIDIBridge: NSObject, WKScriptMessageHandler {
    static let handlerName = "icapMidi"
    static let localID = "local"

    /// The plugin's engine as a port: its name (a pedal's, so the editor connects to it), and
    /// what takes the page's sends to it.
    var local: (name: String, send: ([UInt8]) -> Void)?

    weak var webView: WKWebView?
    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()
    private var started = false
    private var connected = Set<MIDIEndpointRef>()
    private var parsers: [MIDIUniqueID: MIDIParser] = [:]   // (only on the MIDI thread)
    private let lock = NSLock()
    private var pending: [(String, [UInt8])] = []
    private var flushQueued = false

    // MARK: the page's calls

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else { return }
        switch op {
        case "open":
            start()
            sendPorts()
        case "send" where body["id"] as? String == Self.localID:
            guard let data = body["data"] as? [NSNumber] else { return }
            local?.send(data.map { UInt8(truncating: $0) })
        case "send":
            guard let id = body["id"] as? String, let data = body["data"] as? [NSNumber] else { return }
            send(to: id, bytes: data.map { UInt8(truncating: $0) })
        default:
            break
        }
    }

    // MARK: CoreMIDI

    private func start() {
        if started { return }
        started = true
        MIDIClientCreateWithBlock("iCap'n" as CFString, &client) { [weak self] notification in
            if notification.pointee.messageID == .msgSetupChanged {
                DispatchQueue.main.async { self?.refresh() }
            }
        }
        MIDIInputPortCreateWithBlock(client, "iCap'n in" as CFString, &inPort) { [weak self] list, source in
            guard let self, let source else { return }
            let id = MIDIUniqueID(Int(bitPattern: source))
            self.received(list, from: id)
        }
        MIDIOutputPortCreate(client, "iCap'n out" as CFString, &outPort)
        refresh()
    }

    private func refresh() {
        // Listen to every source (its unique ID as the connection's refCon), then tell the page.
        var now = Set<MIDIEndpointRef>()
        for i in 0..<MIDIGetNumberOfSources() {
            let src = MIDIGetSource(i)
            now.insert(src)
            if !connected.contains(src) {
                let id = Self.uniqueID(src)
                MIDIPortConnectSource(inPort, src, UnsafeMutableRawPointer(bitPattern: Int(id)))
            }
        }
        for src in connected.subtracting(now) { MIDIPortDisconnectSource(inPort, src) }
        connected = now
        sendPorts()
    }

    private func sendPorts() {
        var ports: [[String: String]] = []
        for i in 0..<MIDIGetNumberOfSources() {
            let e = MIDIGetSource(i)
            ports.append(["id": "in:\(Self.uniqueID(e))", "name": Self.name(e), "type": "input"])
        }
        for i in 0..<MIDIGetNumberOfDestinations() {
            let e = MIDIGetDestination(i)
            ports.append(["id": "out:\(Self.uniqueID(e))", "name": Self.name(e), "type": "output"])
        }
        if let local {
            ports.append(["id": Self.localID, "name": local.name, "type": "input"])
            ports.append(["id": Self.localID, "name": local.name, "type": "output"])
        }
        guard let json = try? JSONSerialization.data(withJSONObject: ports),
              let text = String(data: json, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.icapMidiPorts && icapMidiPorts(\(text))")
    }

    private func send(to id: String, bytes: [UInt8]) {
        guard id.hasPrefix("out:"), let uid = MIDIUniqueID(id.dropFirst(4)), !bytes.isEmpty else { return }
        var obj = MIDIObjectRef()
        var type = MIDIObjectType.destination
        guard MIDIObjectFindByUniqueID(uid, &obj, &type) == noErr else { return }
        let size = bytes.count + 256
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { buffer.deallocate() }
        let list = buffer.assumingMemoryBound(to: MIDIPacketList.self)
        var packet = MIDIPacketListInit(list)
        packet = MIDIPacketListAdd(list, size, packet, 0, bytes.count, bytes)
        MIDISend(outPort, obj, list)
    }

    private func received(_ list: UnsafePointer<MIDIPacketList>, from id: MIDIUniqueID) {
        var messages: [[UInt8]] = []
        var parser = parsers[id] ?? MIDIParser()
        for packet in list.unsafeSequence() {
            let bytes = withUnsafeBytes(of: packet.pointee.data) { raw in
                Array(raw.prefix(Int(packet.pointee.length)))
            }
            parser.feed(bytes) { messages.append($0) }
        }
        parsers[id] = parser
        if messages.isEmpty { return }
        queue(messages, from: "in:\(id)")
    }

    /// What the plugin's engine said (whole messages, from any thread), for the page.
    func localReceived(_ message: [UInt8]) {
        queue([message], from: Self.localID)
    }

    private func queue(_ messages: [[UInt8]], from id: String) {
        lock.lock()
        for m in messages { pending.append((id, m)) }
        let first = !flushQueued
        flushQueued = true
        lock.unlock()
        if first { DispatchQueue.main.async { self.flush() } }
    }

    private func flush() {
        lock.lock()
        let batch = pending
        pending.removeAll()
        flushQueued = false
        lock.unlock()
        if batch.isEmpty { return }
        var js = "window.icapMidiIn && icapMidiIn(["
        for (k, (id, bytes)) in batch.enumerated() {
            if k > 0 { js += "," }
            js += "[\"\(id)\",[" + bytes.map(String.init).joined(separator: ",") + "]]"
        }
        js += "])"
        webView?.evaluateJavaScript(js)
    }

    private static func uniqueID(_ obj: MIDIObjectRef) -> MIDIUniqueID {
        var id: MIDIUniqueID = 0
        MIDIObjectGetIntegerProperty(obj, kMIDIPropertyUniqueID, &id)
        return id
    }

    private static func name(_ obj: MIDIObjectRef) -> String {
        var name: Unmanaged<CFString>?
        if MIDIObjectGetStringProperty(obj, kMIDIPropertyDisplayName, &name) == noErr, let n = name {
            return n.takeRetainedValue() as String
        }
        return ""
    }
}

/// A script message handler that doesn't keep its target alive (WKUserContentController
/// holds its handlers strongly).
final class WeakHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

/// A MIDI byte stream as whole messages (what Web MIDI hands a page): running status,
/// real-time bytes on their own, SysEx from F0 to F7 however the packets split it.
struct MIDIParser {
    private var message: [UInt8] = []
    private var running: UInt8 = 0
    private var inSysex = false

    private static func dataLength(_ status: UInt8) -> Int {
        switch status {
        case 0x80...0xBF, 0xE0...0xEF, 0xF2: return 2
        case 0xC0...0xDF, 0xF1, 0xF3: return 1
        default: return 0
        }
    }

    mutating func feed(_ bytes: [UInt8], emit: ([UInt8]) -> Void) {
        for b in bytes {
            if b >= 0xF8 { emit([b]); continue }              // real-time, even inside SysEx
            if b == 0xF0 { inSysex = true; message = [b]; continue }
            if inSysex {
                if b == 0xF7 { message.append(b); emit(message); message = []; inSysex = false; continue }
                if b < 0x80 { message.append(b); continue }
                inSysex = false                                // a status cut it short: dropped
                message = []
            }
            if b >= 0x80 {
                running = b < 0xF0 ? b : 0
                message = [b]
                if Self.dataLength(b) == 0 { emit(message); message = [] }
                continue
            }
            if message.isEmpty {
                if running == 0 { continue }                   // data without a status: dropped
                message = [running]
            }
            message.append(b)
            if message.count - 1 == Self.dataLength(message[0]) { emit(message); message = [] }
        }
    }
}
