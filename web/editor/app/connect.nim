## Connecting to a pedal (PEDAL-CONNECT.md): which rig is newer when the
## editor connects, what the dialog says and offers, the rig's sync history
## in the document, and a pedal's stored config as a document. Pure: no DOM,
## so it runs natively (tests/test_connect_editor.nim); the browser side is
## pedal.js.
##
## **The history.** A rig's recent synced versions live in its document,
## `editor.synced`: the fingerprints (8 hex digits, as INFO gives them) of the
## versions it was synced to a pedal at, oldest first, newest last, at most
## `SyncedCap`. A sync is an upload (the version is the fingerprint the
## editor computed, which is the one the pedal takes) or taking the pedal's rig
## (its fingerprint). `playable` keeps only `editor.id` of the editor block, so
## the history never reaches the program or the config.
##
## **The decision**, for the same rig id (otherwise they're different rigs):
##   - the same fingerprint now: the same;
##   - the pedal unchanged since its version (not edited, still that version)
##     and that version in the editor's history: this editor's is newer;
##   - the pedal edited since its version and this editor still at that
##     version: the pedal's is newer;
##   - otherwise (both moved on, or the pedal's version is one this editor
##     never synced: another editor's): both changed.
## A pedal as it came (no rig id, never synced, never edited in its menus:
## whatever its firmware starts with) takes this one without a dialog.

import std/[json, strutils]
import ../../../src/icaptain/rules/document
import ../../../src/icaptain/[rig, config_json, config_io]
import ../../../src/icaptain/models/config
import ./model

const
  SyncedCap* = 20      ## how many synced versions a rig remembers

type
  PedalRig* = object
    ## What INFO says about the rig a pedal holds.
    id*: string            ## the rig's id ("": none, never synced)
    version*: string       ## the fingerprint it was last synced at ("00000000": never)
    fingerprint*: string   ## its fingerprint now
    edited*: bool          ## changed in its menus since

  SyncCase* = enum
    SC_SAME            ## the pedal has this very rig: nothing to do
    SC_FACTORY         ## the pedal is as it came (no id, never synced or edited): this one goes to it
    SC_EDITOR_NEWER    ## the same rig; this editor's has changed since the pedal's version
    SC_PEDAL_NEWER     ## the same rig; the pedal's has changed since this editor's version
    SC_BOTH_CHANGED    ## the same rig; both have changed since they last matched
    SC_DIFFERENT       ## different rigs

  SyncAction* = enum
    SA_NONE            ## nothing moves
    SA_UPLOAD          ## this editor's rig goes to the pedal
    SA_TAKE            ## the pedal's rig replaces this one in the editor
    SA_OPEN            ## the pedal's rig is added to the editor's rigs and opened; this one stays as it is
    SA_TAKE_KEEP       ## keep both: the pedal untouched. The pedal's rig comes here under
                       ## its own name and id; this editor's is kept as another rig, renamed
    SA_SAVE_UPLOAD     ## another rig on the pedal: it's added to the editor's rigs (not opened),
                       ## and this editor's rig goes to the pedal

  SyncChoice* = object
    action*: SyncAction
    label*: string     ## the button
    detail*: string    ## what it does, in a line

  SyncDialog* = object
    kind*: SyncCase
    title*: string
    text*: string
    loud*: bool              ## both changed: say so loudly
    choices*: seq[SyncChoice]  ## the first is the default

proc fp_hex*(fp: uint32): string = to_hex(fp, 8).to_lower_ascii
  ## A fingerprint as INFO and the history write it.

# --- the history -------------------------------------------------------------------

proc synced*(doc: JsonNode): seq[string] =
  ## The rig's recent synced versions, oldest first.
  for v in doc{"editor"}{"synced"}.get_elems:
    if v.kind == JString: result.add v.get_str

proc record_sync*(doc: JsonNode, fingerprint: string) =
  ## Note that the rig was synced at `fingerprint` (newest last; at most
  ## `SyncedCap`; one already there moves to the end).
  if fingerprint == "": return
  if doc{"editor"} == nil or doc["editor"].kind != JObject: doc["editor"] = new_j_object()
  var keep = new_j_array()
  var all = doc.synced
  all.add fingerprint
  var seen: seq[string]
  for i in countdown(all.high, 0):
    if all[i] notin seen: seen.add all[i]
  for i in countdown(min(seen.high, SyncedCap - 1), 0): keep.add %seen[i]
  doc["editor"]["synced"] = keep

# --- the decision --------------------------------------------------------------------

proc sync_case*(editor_id, editor_fp: string, history: openArray[string], pedal: PedalRig): SyncCase =
  ## Which rig is newer (PEDAL-CONNECT.md "Syncing the rig"). `editor_fp` is
  ## this rig's fingerprint now, as the editor computes it (`pedal_upload`).
  let never = pedal.version == "" or pedal.version == "00000000"
  if pedal.id == "" and never and not pedal.edited: return SC_FACTORY
  if pedal.id == "" or editor_id == "" or pedal.id != editor_id: return SC_DIFFERENT
  if pedal.fingerprint == editor_fp: return SC_SAME
  let pedal_moved = pedal.edited or never or pedal.fingerprint != pedal.version
  let editor_moved = editor_fp != pedal.version
  if not pedal_moved and pedal.version in history: SC_EDITOR_NEWER
  elif pedal_moved and not editor_moved: SC_PEDAL_NEWER
  else: SC_BOTH_CHANGED

proc sync_case*(doc: JsonNode, editor_fp: string, pedal: PedalRig): SyncCase =
  sync_case(doc.rig_id, editor_fp, doc.synced, pedal)

proc choice(action: SyncAction, label, detail: string): SyncChoice =
  SyncChoice(action: action, label: label, detail: detail)

proc sync_dialog*(kind: SyncCase, editor_name, pedal_name, copy_name: string): SyncDialog =
  ## What the dialog says and offers. `copy_name`: the name the rig kept under
  ## a new name gets (`kept_name`). No dialog for SC_SAME and SC_FACTORY (no
  ## choices: SA_NONE, SA_UPLOAD).
  result.kind = kind
  let e = "“" & editor_name & "”"
  let p = "“" & pedal_name & "”"
  let c = "“" & copy_name & "”"
  case kind
  of SC_SAME:
    result.title = "In sync"
    result.text = "The pedal has " & e & " as it is here."
    result.choices = @[choice(SA_NONE, "OK", "")]
  of SC_FACTORY:
    result.title = "A new pedal"
    result.text = "The pedal has the setup it came with: " & e & " goes to it."
    result.choices = @[choice(SA_UPLOAD, "OK", "Send " & e & " to the pedal")]
  of SC_EDITOR_NEWER:
    result.title = "This editor's rig is newer"
    result.text = e & " has changed here since it was last sent to the pedal. The pedal has the older version."
    result.choices = @[
      choice(SA_UPLOAD, "Keep the newer", "Send this editor's version to the pedal"),
      choice(SA_TAKE, "Keep the older", "Go back to the pedal's version here"),
      choice(SA_TAKE_KEEP, "Keep both", "Keep both: take the pedal's version here, and keep this editor's as " & c)]
  of SC_PEDAL_NEWER:
    result.title = "The pedal's rig is newer"
    result.text = p & " was changed on the pedal since this editor last sent it."
    result.choices = @[
      choice(SA_TAKE, "Keep the newer", "Take the pedal's version here"),
      choice(SA_UPLOAD, "Keep the older", "Send this editor's version back to the pedal"),
      choice(SA_TAKE_KEEP, "Keep both", "Keep both: take the pedal's version here, and keep this editor's as " & c)]
  of SC_BOTH_CHANGED:
    result.title = "Both have changed"
    result.loud = true
    result.text = e & " has changed here and on the pedal since they last matched. Keeping one loses the other's changes."
    result.choices = @[
      choice(SA_TAKE, "Keep the pedal's", "Take the pedal's version here; this editor's changes are lost"),
      choice(SA_UPLOAD, "Keep this one", "Send this editor's version to the pedal; the pedal's changes are lost"),
      choice(SA_TAKE_KEEP, "Keep both", "Keep both: take the pedal's version here, and keep this editor's as " & c)]
  of SC_DIFFERENT:
    # Another rig, which this editor doesn't have (or not as the pedal has it:
    # one it has goes without asking, `pedal_rig_kept`). `copy_name`: the name
    # the pedal's gets here.
    result.title = "The pedal has a rig this editor doesn't"
    result.text = "The pedal has " & p & ". Sending " & e & " to it replaces that."
    let kept = if c == p: "" else: " as " & c
    result.choices = @[
      choice(SA_SAVE_UPLOAD, "Send " & e & ", keep " & p, "The pedal plays " & e & "; " & p &
             " is added to your rigs" & kept),
      choice(SA_OPEN, "Open " & p, "Work on the pedal's rig here" & kept & "; " & e & " stays in your rigs"),
      choice(SA_UPLOAD, "Send " & e & ", replace " & p, "The pedal plays " & e & "; " & p & " is lost")]

proc sync_dialog*(kind: SyncCase, editor_doc, pedal_doc: JsonNode, rig_names: openArray[string]): SyncDialog =
  ## The dialog, named from the two documents (`pedal_doc`: `doc_from_pedal`,
  ## nil if not read) and the editor's rigs' names.
  let pedal_name = if pedal_doc != nil: pedal_doc.rig_name else: "the pedal's rig"
  if kind == SC_DIFFERENT:                 # the pedal's is the one added here
    return sync_dialog(kind, editor_doc.rig_name, pedal_name, unused_name(pedal_name, rig_names))
  let kept_from = editor_doc.rig_name      # Keep both: this editor's is the one renamed
  var names = @rig_names
  if pedal_doc != nil: names.add pedal_name
  names.add editor_doc.rig_name
  sync_dialog(kind, editor_doc.rig_name, pedal_name, unused_name(kept_from, names))

proc pedal_rig_kept*(pedal: PedalRig, stored: JsonNode): bool =
  ## The pedal's rig is one of this editor's (`stored`, by its id) as they
  ## last matched, unchanged on the pedal since: sending another rig to the
  ## pedal loses nothing, so it goes without asking.
  stored != nil and pedal.id != "" and stored.rig_id == pedal.id and not pedal.edited and
    pedal.version notin ["", "00000000"] and pedal.fingerprint == pedal.version and
    pedal.version in stored.synced

# --- the pedal's rig as a document -------------------------------------------------

type FromPedal* = object
  doc*: JsonNode           ## nil on an error
  dropped*: seq[string]    ## advanced controls the pedal made standard since (`merge`)
  error*: string

proc doc_from_pedal*(blob: string): FromPedal =
  ## A pedal's stored config (READ target 2) as a document (rules/document.merge).
  ## Its `editor` has the pedal's rig id, if any. A compressed advanced
  ## source must be inflated first (the editor never compresses one).
  try:
    let parts = blob_parts(blob)
    if parts.len < 3: return FromPedal(error: "not a config")
    let src = if parts.len > 3: source_json(parts[3]) else: nil
    let (doc, dropped) = merge(parts[1], src, parse_json(parts[0]), parse_json(parts[2]))
    FromPedal(doc: doc, dropped: dropped)
  except CatchableError as e:
    FromPedal(error: e.msg)

proc pedal_fingerprint*(blob: string, pedal: Config = default_config()): string =
  ## The fingerprint a pedal holding `pedal` computes when it takes `blob`
  ## (as io_core's upload: the pedal keeps its own settings and calibration,
  ## and pads the switches to its board's).
  var c = pedal
  load_config_blob(blob, c)
  c.keep_pedal_own(pedal)
  for i in c.switches.len ..< pedal.switches.len: c.switches.add default_switch(uint8(i + 1))
  fp_hex(rig_fingerprint(c))

# --- kept in step, live ------------------------------------------------------------

proc rig_key*(doc: JsonNode): string =
  ## A document as a rig, to know it again: all but the editor's own part
  ## (its history changes with every sync), and which rig it is.
  let d = doc.copy
  d.drop "editor"
  $d & "\n" & doc.rig_id

proc rig_hash(doc: JsonNode): string =
  var h = 2166136261'u32
  for ch in rig_key(doc): h = (h xor uint32(ord(ch))) * 16777619'u32
  fp_hex(h)

proc note_held*(doc: JsonNode, fingerprint: string) =
  ## The document, as it is, was taken from a pedal holding `fingerprint`
  ## (`editor.held`): split again it would be another form of the same rig
  ## (`doc_from_pedal`), so connecting again goes by this, not by that.
  if doc{"editor"} == nil or doc["editor"].kind != JObject: doc["editor"] = new_j_object()
  doc["editor"]["held"] = %*{"fp": fingerprint, "rig": rig_hash(doc)}

proc held_fp*(doc: JsonNode): string =
  ## The fingerprint the pedal it was taken from holds for the document, if
  ## it's unchanged since ("": it's been changed here, or never taken).
  let h = doc{"editor"}{"held"}
  if h != nil and h{"rig"}.get_str == rig_hash(doc): h{"fp"}.get_str else: ""

proc merge_configs*(base, mine, theirs: string): string =
  ## Config blobs both sides changed since they agreed on `base`: the
  ## pedal's (`theirs`) with this editor's changes (`mine`) on top, setting
  ## by setting; one both changed is the pedal's (`rig.merge_rig`). It's
  ## this editor's rig, by its id.
  var b, m, t = default_config()
  if not load_config_blob(base, b) or not load_config_blob(mine, m) or not load_config_blob(theirs, t):
    return theirs
  var r = merge_rig(b, m, t)
  r.system.rig_id = m.system.rig_id
  config_blob(r)

proc in_step*(blob: string): string =
  ## A config blob read off a pedal whose menus changed the rig, as the editor
  ## sends it back to say they're in step: the same rig, no longer "edited"
  ## (the pedal takes it as the version it's synced to, changing nothing
  ## else, SYSEX.md), so the next connect finds them the same.
  var c = default_config()
  if not load_config_blob(blob, c): return blob
  c.system.rig_edited = false
  config_blob(c)

proc source_of*(blob: string): string =
  ## A config blob's advanced source (stored form; "" if none).
  var c = default_config()
  if load_config_blob(blob, c): c.advanced_src else: ""

# --- what each choice leaves --------------------------------------------------------

type SyncPlan* = object
  ## A choice, as steps for the editor, in this order.
  keep_editor*: bool   ## this rig is kept as another (`kept_rig`: a new name and id); with
                       ## `take`, the pedal's then stands in its place under its own name and id
  take*: bool          ## the pedal's (`taken_rig`) replaces this one in the editor
  save*: bool          ## the pedal's (`taken_rig`, renamed if a rig has its name) is added, not opened
  open*: bool          ## the pedal's (`taken_rig`, renamed if a rig has its name) is added and opened
  upload*: bool        ## this editor's rig (after `take` or `open`: the one taken) goes to the
                       ## pedal; then `record_sync` its fingerprint. (A rig taken goes as what
                       ## the pedal holds for it, which it has: nothing's sent. Split again it
                       ## needn't be the same bytes: `merge` spells out the pedal's standard
                       ## switches as gear, into the advanced source.)

proc plan*(action: SyncAction): SyncPlan =
  case action
  of SA_NONE: SyncPlan()
  of SA_UPLOAD: SyncPlan(upload: true)
  of SA_TAKE: SyncPlan(take: true, upload: true)
  of SA_OPEN: SyncPlan(open: true, upload: true)
  of SA_TAKE_KEEP: SyncPlan(keep_editor: true, take: true)    # the pedal isn't changed
  of SA_SAVE_UPLOAD: SyncPlan(save: true, upload: true)

proc taken_rig*(pedal_doc, editor_doc: JsonNode, pedal_fp, new_id: string): JsonNode =
  ## The pedal's rig as the editor's: its id (the pedal's, else `new_id`), and
  ## the history the editor had for that id, plus this sync.
  result = pedal_doc.copy
  let id = if pedal_doc.rig_id != "": pedal_doc.rig_id else: new_id
  result.drop "editor"
  result.set_rig_id id
  if editor_doc != nil and editor_doc.rig_id == id:
    for v in editor_doc.synced: result.record_sync v
  result.record_sync pedal_fp

proc kept_name*(name: string, rig_names: openArray[string]): string =
  ## The name a rig kept under a new name gets.
  unused_name(name, rig_names)

proc kept_rig*(doc: JsonNode, rig_names: openArray[string], new_id: string, keep_id = false): JsonNode =
  ## A rig kept in the editor under a new name: a name no other rig has, a
  ## new id (its own with `keep_id`, if it has one: another rig, not a copy),
  ## and no history (this copy has never been on a pedal).
  result = doc.copy
  result.drop "editor"
  if doc{"editor"}{"kept"} != nil: result["editor"] = %*{"kept": doc["editor"]["kept"].copy}
  result.set_rig_id(if keep_id and doc.rig_id != "": doc.rig_id else: new_id)
  result["name"] = %kept_name(doc.rig_name, rig_names)

# --- the pedal's own settings ---------------------------------------------------------

type PedalSettingRow* = object
  ## One of the pedal's own settings (rig.nim's PedalSetting, by its system.json
  ## key, as SETTINGS frames name them), as the editor shows it.
  key*, label*: string
  check*: bool         ## on or off; else one of `choices` (by number), else a number in lo..hi
  choices*: seq[string]
  lo*, hi*: int
  note*: string        ## said under it

proc row(key, label: string, lo = 0, hi = 0, check = false): PedalSettingRow =
  PedalSettingRow(key: key, label: label, check: check, lo: lo, hi: hi)

const UsbRoleNote* = "From the pedal's next power-on. On, the pedal drives a USB MIDI " &
  "device (a modeller) and this editor can't reach it; hold switch 1 while powering " &
  "it on to turn it off (holding 6 turns it on)."

proc pedal_setting_rows*(board: JsonNode): seq[PedalSettingRow] =
  ## The settings this pedal has, from its board descriptor (READ target 3):
  ## a radio's only with a radio, DIN thru only with DIN, the battery's only
  ## with a battery. In the pedal's menus' words.
  if board{"display"}{"present"}.get_bool(false) or board{"leds"}{"pin"}.get_int(-2) >= 0:
    result.add row("brightness", "Brightness", 0, 100)
  if board{"battery_adc"}.get_int(-2) >= 0:
    result.add row("show_battery", "Battery meter", check = true)
    result.add row("battery_charging", "Charge battery", check = true)
  result.add row("thru_usb", "Thru: USB to USB", check = true)
  if board{"din"}.get_bool(false):
    result.add row("thru_din", "Thru: DIN and USB", check = true)
  if board{"radio"}.get_bool(false):
    result.add row("radio_on", "Wireless", check = true)
    if board{"radio_kind"}.get_str("") != "ble":   # (BLE MIDI has no ID to pick: ESP32-S3.md)
      result.add row("radio_id", "Wireless ID", 0, 255)
  result.add PedalSettingRow(key: "usb_role", label: "USB host mode", check: true, note: UsbRoleNote)

# --- a click on the drawing's switches (PEDAL-CONNECT.md, "One mode") -----------------------------

type
  ClickUse* = enum
    ## What a click (a tap) on one of the drawing's switches does; the pedal
    ## is live either way. Kept per device (main.nim's `ClickKey`).
    ClickPlay = "play"    ## presses it; the selection stays
    ClickBoth = "both"    ## presses it and selects it
    ClickEdit = "edit"    ## selects it; it isn't pressed

proc click_use_of*(stored: string, touch: bool): ClickUse =
  ## This device's setting, as stored; none yet: Both with a mouse, Play on a
  ## touch screen (a tap is a press there).
  for c in ClickUse:
    if stored == $c: return c
  if touch: ClickPlay else: ClickBoth

proc click_does*(use: ClickUse, meta, ctrl, alt, mac: bool): tuple[press, select: bool] =
  ## One click, with its modifiers: ⌘-click (Ctrl-click off a Mac) only
  ## selects, ⌥-click (Alt) only presses, whatever the setting. On a Mac
  ## Ctrl-click is a right-click: nothing (the context menu's, one day). Shift
  ## does nothing of its own (kept for selecting several).
  if mac and ctrl: return (false, false)
  if (if mac: meta else: ctrl): return (false, true)
  if alt: return (true, false)
  case use
  of ClickPlay: (true, false)
  of ClickBoth: (true, true)
  of ClickEdit: (false, true)

proc press_selects*(use: ClickUse): bool =
  ## A switch pressed on the pedal itself selects it here (when clicks select).
  use != ClickPlay
