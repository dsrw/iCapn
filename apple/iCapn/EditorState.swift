import Foundation

/// What the editor tells the app after it draws (main/native_app.nim `native_state`), for the native
/// toolbar, menus and panel. Sent only when it changes.
struct EditorState: Decodable, Equatable {
    /// A row of Your rigs: here, on the pedal connected, or both (PEDAL-CONNECT.md, "Your rigs").
    struct Rig: Decodable, Equatable {
        let id: String             // here: its id ("": only on the pedal)
        let name: String
        var tag = ""               // "Only here", "Only on the pedal" (else none: both, or no pedal)
        var onPedal = false        // the pedal keeps it too
        var serial = 0             // on the pedal: its saved rig's serial (0: not)

        enum CodingKeys: String, CodingKey { case id, name, tag, onPedal, serial }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            tag = try c.decodeIfPresent(String.self, forKey: .tag) ?? ""
            onPedal = try c.decodeIfPresent(Bool.self, forKey: .onPedal) ?? false
            serial = try c.decodeIfPresent(Int.self, forKey: .serial) ?? 0
        }
    }

    /// What the page would say in its toast: a status (the app's pill) or something that went wrong (an
    /// alert), with its button's words (Undo, Delete; "": none). Each once, by its id.
    struct Notice: Decodable, Equatable {
        let id: Int
        let text: String
        var error = false
        var action = ""

        enum CodingKeys: String, CodingKey { case id, text, error, action }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(Int.self, forKey: .id)
            text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
            error = try c.decodeIfPresent(Bool.self, forKey: .error) ?? false
            action = try c.decodeIfPresent(String.self, forKey: .action) ?? ""
        }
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
    var pick = ""                  // picking (or a group's gear chosen): what to do ("": not)
    var pickEnd = ""               // its button: "Cancel" or "Done"
    var pickAdd = ""               // what + makes for the pick: "gear", "group" or nothing
    var notice: Notice? = nil      // what the page says (nil: nothing now)

    enum CodingKeys: String, CodingKey {
        case rig, rigId, rigs, examples, canUndo, canRedo, mode, panelOpen, title, problems, pedal, unavailable, busy
        case pick, pickEnd, pickAdd, notice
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
        pick = try c.decodeIfPresent(String.self, forKey: .pick) ?? ""
        pickEnd = try c.decodeIfPresent(String.self, forKey: .pickEnd) ?? ""
        pickAdd = try c.decodeIfPresent(String.self, forKey: .pickAdd) ?? ""
        notice = try c.decodeIfPresent(Notice.self, forKey: .notice)
    }
}
