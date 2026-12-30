import Foundation

/// What the editor tells the app after it draws (main.nim `native_state`), for the native
/// toolbar, menus and panel. Sent only when it changes.
struct EditorState: Decodable, Equatable {
    struct Rig: Decodable, Equatable {
        let id: String
        let name: String
    }

    struct Problem: Decodable, Equatable {
        let label: String
        let text: String
        /// It stops the rig running (errors come first; the rest are notes).
        let blocks: Bool?
    }

    var rig = ""
    var rigId = ""
    var rigs: [Rig] = []
    var examples: [String] = []
    var canUndo = false
    var canRedo = false
    var mode = "select"            // "select" or "play"
    var panelOpen = false          // (a narrow window: the panel shown over the pedal)
    var title = ""                 // what's selected ("" when nothing is)
    var problems: [Problem] = []
    var pedal = "none"             // "none", "connecting", "connected", "lost", "firmware"
    var unavailable = ""           // why Connect can't (empty: it can)
    var busy = false               // the editor's own dialog or a pick is open: no new things

    enum CodingKeys: String, CodingKey {
        case rig, rigId, rigs, examples, canUndo, canRedo, mode, panelOpen, title, problems, pedal, unavailable, busy
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rig = try c.decodeIfPresent(String.self, forKey: .rig) ?? ""
        rigId = try c.decodeIfPresent(String.self, forKey: .rigId) ?? ""
        rigs = try c.decodeIfPresent([Rig].self, forKey: .rigs) ?? []
        examples = try c.decodeIfPresent([String].self, forKey: .examples) ?? []
        canUndo = try c.decodeIfPresent(Bool.self, forKey: .canUndo) ?? false
        canRedo = try c.decodeIfPresent(Bool.self, forKey: .canRedo) ?? false
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "select"
        panelOpen = try c.decodeIfPresent(Bool.self, forKey: .panelOpen) ?? false
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        problems = try c.decodeIfPresent([Problem].self, forKey: .problems) ?? []
        pedal = try c.decodeIfPresent(String.self, forKey: .pedal) ?? "none"
        unavailable = try c.decodeIfPresent(String.self, forKey: .unavailable) ?? ""
        busy = try c.decodeIfPresent(Bool.self, forKey: .busy) ?? false
    }
}
