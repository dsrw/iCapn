## What the editor holds: the selection, what's open, what the pedal last said. (Part of main.nim,
## which includes it.)

# --- state ----------------------------------------------------------------------------------

type
  LabScreen = object
    ## A MiniLab 3's screen as the pedal left it: two lines, and a popup's bar
    ## (0..127; -1: plain text). Nothing sent: `sent` false (its screen dark).
    sent: bool
    l1, l2: string
    bar: int
    knob: bool                    ## a knob's popup (a dial beside its lines), not a fader's or a pad's (a gauge)

  Sel = object
    t, id: string     ## t: "" | "gear" | "group" | "switch" | "exp" | "enc" | "pad" | "page" | "settings" | "rig"
                      ## (a pad the pedal plays: id "gear/pad")
    scroll: int       ## in the history: where the panel was scrolled when it was left

  Pick = ref object
    ## The right panel asking for something on the left.
    key, prompt: string
    want: Want
    current: seq[(string, string)]
    many: bool
    no_memory: bool   ## gear that sends: not the Pedal
    use: PartUse      ## which of its parts: any, those a step sets, or its own
    part: string      ## the part it has now ("": any of the gear's): a switch acting on it is "now"
    done: proc (t, id: string)
    part_done: proc (gid, pid: string)
      ## gear's part at once, picked on the pedal drawing (nil: the picker
      ## takes only gear, or a group)
    ctl_ok: proc (t, id: string): string
      ## a control on the drawing itself (one to mirror: CONTROLLERS.md): why one can't
      ## be picked ("": it can); nil: gear or a group
    src_ctl: proc (t, id: string): string
      ## State: gear with a toggle or a list, a group, or a control (this says why one
      ## can't be: "" it can); nil: any other pick

var
  doc: JsonNode
  past, future: seq[JsonNode]
  sel: Sel
  hist: seq[Sel]
  shown_place: string           ## what the panel showed last render (selection and page)
  back_scroll = -1              ## going back: where to scroll the panel to (else the top)
  page = ""                 ## the page shown: the pedal's
  page_going = ""           ## a page the pedal was asked to go to, not yet answered ("": none)
  click_use = CLICK_EDIT    ## what a click on a switch does: Select at every load
  mac = false               ## on a Mac: ⌘ selects (Ctrl-click is a right-click there)
  picking: Pick
  bind_was = ""             ## what the pedal's screen showed last, picking (`screen_bind`)
  sim_frames = 0            ## the simulator's frames drawn (now and then every screen painted again)
  lab_bank: Table[string, int]  ## per MiniLab: its pads' bank drawn (0: A, pads 1-8; 1: B, 9-16)
  group_edit = ""           ## a group while choosing its gear
  short_tab = ""            ## a short window (a plugin's, a phone on its side): the left's section shown
  short_was = false         ## the window short when last drawn (a resize across redraws)
  tab_pick: Pick            ## the pick, and the group choosing its gear, its tab was chosen for
  tab_group = ""
  pick_focus = ""           ## a pick just made: its button in the panel, focused next frame
  notice = ""
  notice_act: proc ()           ## the notice's button ("Undo"), if any
  notice_label = "Undo"         ## what its button says
  notice_error = false          ## something went wrong (the app: an alert), not a status (its pill)
  notice_id = 0                 ## (each notice's own number: the app shows each once)
  rig_order: seq[string]        ## the rigs' ids, last opened first (the current one first)
  notice_timer = 0
  up: Upload                ## what the simulator boots with, or why it can't
  probs: seq[Problem]
  open_menu = ""            ## "name" | "problems" | ""
  open_rows: seq[string]    ## gear's compact rows opened with ⋯: "gear/part"
  open_all: seq[string]     ## a gear's kinds opened with Open all: "gear/toggles"
  panel_open = false        ## a narrow window (a phone): the panel shown, over the pedal
  selects = 0               ## `select` calls: a click on the pedal's side that made none closes the panel
  selects_at_down = 0
  choosing_at_down = false  ## picking or choosing a group's gear when the click began: it doesn't close the panel
  sim_loading = false       ## its engine being fetched: it starts when that's done
  sim_load_error = ""       ## ...or why it couldn't be
  dev = false
  sim: JsSim
  sim_image: JsImage
  leds: array[MAX_SWITCHES, string]
  sw_down: array[MAX_SWITCHES, bool]
  exp_pos: array[MAX_JACKS, int]
  toe_down: array[MAX_JACKS, bool]
  push_down = false
  pedal_home = true               ## the pedal's screen is home (its stream says; till then, home)
  log_snap = false                ## the pedal sent something: the MIDI log goes to its newest
  if_lights: seq[string]          ## switches ("page:index") whose light was made If…: its form stays up
  g_on: Table[string, bool]       ## what the pedal last sent, per part: "gear.part"
  g_opt: Table[string, string]
  g_knob: Table[string, int]
  g_pad: Table[string, int]       ## a pad's color as the computer last sent it (PADS.md: `PadColor`)
  g_pad_out: Table[string, int]   ## a pad the pedal plays: the light it last sent it, by "gear/pad" (`PadColor`)
  pad_down: seq[string]           ## pads pressed here (Play), "gear/pad"
  g_pad_rgb: Table[string, int]   ## a MiniLab's pad the pedal plays: the color it last sent it (7-bit RGB,
                                  ## 0xRRGGBB each 0..127), by "gear/pad"
  lab_said: LabScreen             ## what a MiniLab's screen shows of what the pedal sent it (CONTROLLERS.md):
                                  ## its popup a moment, else its plain text
  lab_text: LabScreen             ## ...the plain text it last sent
  lab_popup_at = 0.0              ## ...when it last sent a popup
  dial_pos: Table[string, int]    ## a controller's fader, or an absolute knob, where Play left it, by "gear/part"
  dial_drag = ""                  ## the knob or fader a drag is turning (Play), "gear/part"
  enc_angle: Table[string, float] ## an encoder's ridges, as turned here: "pedal", or a controller's ("gear/part")
  dial_drag_y = 0.0               ## ...where the pointer was when it last sent
  pads_link = 0                   ## the rig's controllers as the pedal says (its stream, CONTROLLERS.md): 0
                                  ## none played; else 1, plus 1 while Akai's answer, plus 2 while Arturia's
  sim_states: seq[tuple[id: string, names: seq[string]]]   ## the running program's memories, by number
  midi_log: seq[string]           ## newest last
  pedal: JsSim                    ## a real pedal, connected or coming back (nil: the simulator)
  local_midi: JsSim               ## the MIDI devices on this computer for the simulator (pedal.js: LocalMidi;
                                  ## nil: none here, or the plugin's)
  pedal_state = ""                ## "connecting" | "connected" | "lost" | ""
  pedal_ready = false             ## synced since it connected: edits go to it
  pedal_listening = false         ## pedal_event is on its stream
  pedal_page = -1                 ## the page the pedal (or the simulator) last said it's on, by number
  pedal_rows: seq[PedalSettingRow]  ## its own settings, as its board has them
  pedal_settings: JsonNode        ## their values, as it last said
  sync_open = false               ## the sync dialog is up
  sync_dlg: SyncDialog
  sync_pedal_doc: JsonNode        ## the pedal's rig, read for the dialog (nil if it couldn't be)
  sync_pedal_old = false          ## it couldn't be because it's in an older format
  sync_pedal_fp = ""
  sync_pedal_blob = ""            ## ...as it holds it: its config blob and program
  sync_pedal_prog: seq[uint8]
  fw_pedal: JsSim                 ## a pedal with other firmware: held to update it, not standing in for the simulator
  fw_dlg: JsonNode                ## the firmware dialog (nil: closed): {kind: "other" | "old", firmware}
  fw_progress = -1.0              ## updating the pedal: 0..1 (-1: not updating)
  fw_error = ""
  learn_gear = ""                 ## the gear whose MIDI learn is open ("": none)
  learn_step = -1                 ## stepping through on the pedal: the row up (-1: the list)
  learn_sent: seq[int]            ## the rows sent since it opened: "Sent" shows by each
  learn_timer = 0
  deleted_rig = ""                ## the rig just deleted while connected: the pedal's, it goes without asking
  pedal_saved: JsonNode           ## the connected pedal's saved rigs (RIGS: {count, free, total, rigs}), as last read; nil: not yet
  pedal_full: seq[string]         ## rigs opened while connected the pedal had no room to keep (this connection)
  keep_id = ""                    ## the rig opened while connected, to keep on the pedal once it plays it (`keep_on_pedal`)
  keep_replace = 0                ## ...over this saved rig of the pedal's (0: none, or its own copy, which the pedal keeps)
  sync_copy = 0                   ## the dialog's pedal rig is its saved rig of this serial (0: the one it plays)
  listed_for = ""                 ## the rig open when the pedal's list was last asked for
  pedal_saving = 0                ## saves on the pedal on their way (an upload waits for them: one transfer at a time)
  pedal_uploads = 0               ## uploads to the pedal on their way, whichever `Live` sent them (a save, or another's upload, waits)

proc say(text: string, act: proc () = nil, label = "Undo", error = false) =
  ## A notice: a status (a toast here; the app's pill), or with `error` something that went wrong
  ## (a toast marked so; the app's alert). With a button (`act`, `label`): Undo, or what to do about
  ## it, which stays until it's pressed or closed.
  notice = text
  notice_act = act
  notice_label = label
  notice_error = error
  inc notice_id
  clear_timeout(notice_timer)
  if act == nil or label == "Undo":
    notice_timer = set_timeout(proc () = notice = ""; redraw(), (if error: 10000 else: 6000))

proc oops(text: string, act: proc () = nil, label = "") =
  ## Something went wrong: `say`'s error.
  say(text, act, label, error = true)

var ctl_pages: Table[string, string]
var ctl_pages_coming: seq[string]          # controllers to take to their page shown once the upload's in (a page just added)
  ## The page each controller with pages is on (CONTROLLERS.md, "Pages": each its own),
  ## as the pedal says (its `<gear>.page` memory) or its tabs here took it.

proc cur_page(owner = PEDAL_ID): string =
  ## The page shown of the pedal's, or of a controller's (`owner`); "": one page.
  if not doc.paged(owner): return ""
  let ids = doc.page_ids(owner)
  let p = if owner == PEDAL_ID: page else: ctl_pages.get_or_default(owner)
  if p in ids: p else: ids[0]

proc page_of(s: Slot): string = cur_page(s.owner_of)
  ## The page a control's place shows: its owner's.

const PADS_A_BANK = 8           ## a MiniLab's pads a bank

proc sw_slot(i: int): Slot = Slot(kind: "switch", index: i)
proc exp_slot(j: int): Slot = Slot(kind: "expression", index: j)
const ENC_SLOT = Slot(kind: "encoder", index: 0)

proc slot_of_sel(s: Sel): Slot =
  case s.t
  of "switch": sw_slot(parse_int(s.id))
  of "exp": exp_slot(parse_int(s.id))
  of "pad": Slot(kind: "pad", pad: s.id)
  of "dial":
    let k = s.id.find('/')
    doc.dial_slot(s.id[0 ..< k], s.id[k + 1 .. ^1])
  else: ENC_SLOT

proc ctl_of(s: Sel): JsonNode = doc.control(slot_of_sel(s), page_of(slot_of_sel(s)))

proc drawn_slot(s: Slot): (string, string) =
  ## Where a place is on the drawing.
  case s.kind
  of "switch": ("switch", $s.index)
  of "expression": ("exp", $s.index)
  of "pad": ("pad", s.pad)
  of "dial", "fader": ("dial", s.pad)
  else: (if s.pad != "": ("dial", s.pad) else: ("enc", "0"))

# --- the document ------------------------------------------------------------------------------

proc restart_sim()
proc resend_sim_cal()

# --- an expression pedal's calibration (the pedal's own: SYSEX.md, "Calibrating a jack") ----------

proc link_can_calibrate(s: JsSim): bool {.importjs: "((s) => !!(s.link && s.link.calibrate))(#)".}
proc link_calibrate(s: JsSim, j: int, on: bool) {.
  importjs: "((s, j, on) => s.link.calibrate(j, on).catch((e) => s.onError && s.onError(e)))(#, #, #)".}
proc link_calibrating(s: JsSim, j: int): seq[int] {.
  importjs: "((s, j) => { const c = s.link && s.link.calibrating; return c && c.index === j ? [c.reading, c.lowest, c.highest] : []; })(#, #)".}
  ## Jack j's reading, lowest and highest since Calibrate… (the ADC's counts); none yet: empty.
proc link_read_cal(s: JsSim, done: proc (cal: seq[int])) {.
  importjs: "((s, d) => s.link.readSettings().then((x) => d([1, 2, 3, 4].flatMap((n) => [x['exp' + n + '_cal_min'] ?? -1, x['exp' + n + '_cal_max'] ?? -1])), () => d([])))(#, #)".}
proc link_write_cal(s: JsSim, j, lo, hi: int, done: proc (ok: bool)) {.
  importjs: "((s, j, lo, hi, d) => s.link.writeSettings({['exp' + (j + 1) + '_cal_min']: lo, ['exp' + (j + 1) + '_cal_max']: hi}).then(() => d(true), () => d(false)))(#, #, #, #, #)".}

var
  cal_jack = 0                          ## the expression pedal (1-based) being calibrated (0: none)
  cal_of: JsSim                         ## the pedal (or simulator) `cal_known` is of
  cal_known: seq[int]                   ## its jacks' heel and toe, as it said (empty: not yet read)
  cal_reading = false
  sim_cal: array[MAX_JACKS, (int, int)] ## the simulator's, kept here: it restarts with every change

proc update_sim()
proc stop_sim()
proc pedal_sync(connecting = false)
proc store_rig(d: JsonNode)

var syncing = false               ## deciding (opening the pedal's rig mustn't start it again)

type
  Adding = ref object
    ## Add gear open (`gear_picker`): what's typed, the row Enter adds, the gear it fills in.
    query: string
    hi: int
    fill: string                  ## blank gear it says what is ("": new gear)
    replace: string               ## gear Change… puts another device in place of ("": none)
    focus: bool                   ## its search box to be focused (just opened)

  Replacing = ref object
    ## Change… chosen: what putting device `k` in place of gear `gid` does, to confirm.
    gid: string
    k: int
    plan: ReplacePlan

  Updating = ref object
    ## Update to the list's map: where gear `gid` and its device's map differ, and those picked.
    gid: string
    items: seq[UpdateItem]
    picked: seq[string]

const
  RECENT_GEAR_KEY = "icapn-recent-gear"   ## the gear list's devices added lately (ids), here
  PICKER_ROWS = 40                        ## the most results shown (then "Show all")

var adding: Adding                ## Add gear, open
var replacing: Replacing          ## Change…'s choice, to confirm
var updating: Updating            ## Update to the list's map, open

type Making = ref object
  ## Make it an action…, open: the Send MIDI step (its place among `send_steps`), the
  ## action's name, the gear it goes on ("": none picked; NEW_GEAR: new gear on its
  ## channel), the other steps sending the same and those ticked to switch too.
  k: int
  name: string
  gid: string
  others: seq[int]
  picked: seq[int]

const NEW_GEAR = "\u0001new"
var making: Making                ## Make it an action…, open
var adding_all = false            ## every result shown
var sim_board = ""                 ## the board the simulator runs as ("": the STD10)
