// RigFolder.swift's files on this Mac (no iCloud: a folder of the test's), as the app and the
// plugin use them: `apple/tests/run.sh`. What the page sends, what's written, what's read back
// when something else changes the folder (another device, Files, the other of app and plugin).
import Foundation

var failed = 0
func check(_ name: String, _ ok: Bool, _ extra: String = "") {
    print((ok ? "ok   " : "FAIL ") + name + (extra.isEmpty ? "" : "  (" + extra + ")"))
    if !ok { failed += 1 }
}
func rig(_ id: String, _ name: String, _ more: String = "") -> String {
    "{\n  \"icapn\": 1,\n  \"name\": \"\(name)\",\n  \"editor\": {\"id\": \"\(id)\"}\(more)\n}"
}
func files(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
}
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rigfolder-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
try! rig("old1", "Already here").write(to: dir.appendingPathComponent("Already here.json"), atomically: true, encoding: .utf8)
try! "not a rig".write(to: dir.appendingPathComponent("notes.json"), atomically: true, encoding: .utf8)

let f = RigFolder(folder: dir)
var pushes: [[String: Any]] = []
f.push = { json in pushes.append(try! JSONSerialization.jsonObject(with: json.data(using: .utf8)!) as! [String: Any]) }
var opened = false
f.open { opened = true }
while !opened { wait(0.05) }

let seed = f.seed.source
check("the seed has the rig that was there", seed.contains("old1") && seed.contains("Already here"))
check("...and not a file that isn't a rig", !seed.contains("not a rig"))

f.received("put", id: "a", text: rig("a", "Band rig"))
f.onQueue { f.flush() }
check("a new rig: <its name>.json", files(dir).contains("Band rig.json"), files(dir).joined(separator: ", "))
f.received("put", id: "a", text: rig("a", "Night rig"))
f.onQueue { f.flush() }
check("renamed: its file too", files(dir).contains("Night rig.json") && !files(dir).contains("Band rig.json"), files(dir).joined(separator: ", "))
f.received("put", id: "b", text: rig("b", "Night rig"))
f.onQueue { f.flush() }
check("another of that name: Night rig 2.json", files(dir).contains("Night rig 2.json"), files(dir).joined(separator: ", "))
f.received("put", id: "c", text: rig("c", "a/b: c"))
f.onQueue { f.flush() }
check("what a file name can't hold: -", files(dir).contains("a-b- c.json"), files(dir).joined(separator: ", "))
f.onQueue { f.scan(push: true) }
wait(0.1)
check("its own writes aren't told back to the page", pushes.isEmpty, "\(pushes)")

wait(1.1)                                   // (a later modification date)
try! rig("a", "Night rig", ",\n  \"x\": 1").write(to: dir.appendingPathComponent("Night rig.json"), atomically: true, encoding: .utf8)
f.onQueue { f.scan(push: true) }
wait(0.1)
let p1 = pushes.last?["rigs"] as? [String: Any]
check("changed elsewhere: the page told", (p1?["a"] as? String)?.contains("\"x\": 1") == true, "\(pushes)")

try! rig("", "Dropped in").write(to: dir.appendingPathComponent("Dropped in.json"), atomically: true, encoding: .utf8)
pushes = []
f.onQueue { f.scan(push: true) }
wait(0.1)
let p2 = pushes.last?["rigs"] as? [String: Any] ?? [:]
let derived = p2.keys.first { $0.hasPrefix("f") } ?? ""
check("a file put in by hand, with no id: one from its name", !derived.isEmpty && p2.count == 1, "\(p2.keys)")
let order = ((try? JSONSerialization.jsonObject(with: ((pushes.last?["index"] as? String) ?? "").data(using: .utf8)!)) as? [String: Any])?["order"] as? [String] ?? []
check("...and listed", order.contains(derived), "\(order)")

try! FileManager.default.removeItem(at: dir.appendingPathComponent("Night rig 2.json"))
pushes = []
f.onQueue { f.scan(push: true) }
wait(0.1)
let p3 = pushes.last?["rigs"] as? [String: Any] ?? [:]
check("deleted elsewhere: the page told it's gone", p3["b"] is NSNull, "\(p3)")

f.received("drop", id: "a", text: "")
f.onQueue { }
check("deleted here: its file goes", !files(dir).contains("Night rig.json"), files(dir).joined(separator: ", "))

wait(1.1)                                   // (a later modification date)
try! rig("c", "Outside").write(to: dir.appendingPathComponent("a-b- c.json"), atomically: true, encoding: .utf8)
f.received("put", id: "c", text: rig("c", "Pending"))    // (not written yet: a moment after)
pushes = []
f.onQueue { f.scan(push: true) }
wait(0.1)
check("the page's own edit not yet written wins over one from outside", !(pushes.last.map { "\($0)" } ?? "").contains("Outside") &&
      ((try? String(contentsOf: dir.appendingPathComponent("Pending.json"), encoding: .utf8)) ?? "").contains("Pending"),
      files(dir).joined(separator: ", "))

f.received("index", id: "", text: "{\"current\":\"c\",\"order\":[\"c\",\"old1\"]}")
f.onQueue { }
let s2 = f.seed.source
check("the seed keeps the page's order, new ones first", s2.contains("current") && s2.contains("old1"))

try? FileManager.default.removeItem(at: dir)
print(failed == 0 ? "all passed" : "\(failed) failed")
exit(failed == 0 ? 0 : 1)
